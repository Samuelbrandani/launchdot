import Darwin
import Foundation

public struct LibprocTable: ProcessTable {
    private static let pathBufferSize = 4_096
    private static let fallbackArgumentBufferSize = 262_144
    private static let extraPIDSlots = 64
    private static let extraDescriptorSlots = 16
    private static let socketDescriptorType: UInt32 = 2
    private static let tcpSocketKind: Int32 = 2
    private static let tcpListenState: Int32 = 1

    private let arguments = ArgumentReader()

    public init() {}

    public func allPIDs() -> [Int32] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(estimatedCount) + Self.extraPIDSlots)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }

    public func record(for pid: Int32) -> ProcessRecord? {
        var info = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size else { return nil }
        let longName = Self.text(of: info.pbsd.pbi_name)
        let shortName = Self.text(of: info.pbsd.pbi_comm)
        let started = TimeInterval(info.pbsd.pbi_start_tvsec) + TimeInterval(info.pbsd.pbi_start_tvusec) / 1_000_000
        return ProcessRecord(
            pid: pid,
            parentPID: Int32(truncatingIfNeeded: info.pbsd.pbi_ppid),
            userID: info.pbsd.pbi_uid,
            name: longName.isEmpty ? shortName : longName,
            startedAt: Date(timeIntervalSince1970: started),
            residentBytes: info.ptinfo.pti_resident_size
        )
    }

    public func commandLine(for pid: Int32) -> ProcessCommandLine? {
        if let parsed = arguments.read(pid: pid) {
            return parsed
        }
        var buffer = [CChar](repeating: 0, count: Self.pathBufferSize)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return ProcessCommandLine(executablePath: String(cString: buffer), arguments: [])
    }

    public func listeningPorts(for pid: Int32) -> [UInt16] {
        let listSize = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard listSize > 0 else { return [] }
        let slots = Int(listSize) / MemoryLayout<proc_fdinfo>.stride + Self.extraDescriptorSlots
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: slots)
        let filledBytes = descriptors.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard filledBytes > 0 else { return [] }
        let count = Int(filledBytes) / MemoryLayout<proc_fdinfo>.stride
        var ports: Set<UInt16> = []
        for descriptor in descriptors.prefix(count) where descriptor.proc_fdtype == Self.socketDescriptorType {
            if let port = Self.listeningPort(pid: pid, descriptor: descriptor.proc_fd) {
                ports.insert(port)
            }
        }
        return ports.sorted()
    }

    private static func listeningPort(pid: Int32, descriptor: Int32) -> UInt16? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, size) == size else { return nil }
        guard info.psi.soi_kind == tcpSocketKind else { return nil }
        let tcp = info.psi.soi_proto.pri_tcp
        guard tcp.tcpsi_state == tcpListenState else { return nil }
        return UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport))
    }

    private static func text<Storage>(of tuple: Storage) -> String {
        withUnsafeBytes(of: tuple) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private final class ArgumentReader: @unchecked Sendable {
        private let lock = NSLock()
        private let capacity: Int
        private let buffer: UnsafeMutableRawPointer

        init() {
            var maximum: Int32 = 0
            var size = MemoryLayout<Int32>.size
            var mib: [Int32] = [CTL_KERN, KERN_ARGMAX]
            let succeeded = sysctl(&mib, UInt32(mib.count), &maximum, &size, nil, 0) == 0 && maximum > 0
            capacity = succeeded ? Int(maximum) : LibprocTable.fallbackArgumentBufferSize
            buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: MemoryLayout<Int32>.alignment)
        }

        deinit {
            buffer.deallocate()
        }

        func read(pid: Int32) -> ProcessCommandLine? {
            lock.withLock {
                var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
                var size = capacity
                guard sysctl(&mib, UInt32(mib.count), buffer, &size, nil, 0) == 0, size > 0 else { return nil }
                return ProcArgumentsParser.parse(UnsafeRawBufferPointer(start: buffer, count: size))
            }
        }
    }
}

extension ProcessScanner {
    public init() {
        self.init(table: LibprocTable())
    }
}
