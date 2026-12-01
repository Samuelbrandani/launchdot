import Foundation

public enum ChildProcessError: Error, Equatable {
    case notStarted
    case pseudoTerminalUnavailable(Int32)
    case terminalClosed
    case writeFailed(Int32)
}

final class PseudoTerminal: @unchecked Sendable {
    static let rows: UInt16 = 50
    static let columns: UInt16 = 200
    private static let readChunkSize = 65_536

    private let master: Int32
    private let slave: Int32
    private let lock = NSLock()
    private var masterIsOpen = true
    private var slaveIsOpen = true
    private var source: DispatchSourceRead?

    init() throws {
        var masterDescriptor: Int32 = 0
        var slaveDescriptor: Int32 = 0
        var size = winsize(ws_row: Self.rows, ws_col: Self.columns, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterDescriptor, &slaveDescriptor, nil, nil, &size) == 0 else {
            throw ChildProcessError.pseudoTerminalUnavailable(errno)
        }
        master = masterDescriptor
        slave = slaveDescriptor
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(slave, F_SETFD, FD_CLOEXEC)
        var attributes = termios()
        if tcgetattr(slave, &attributes) == 0 {
            attributes.c_lflag &= ~tcflag_t(ECHO)
            _ = tcsetattr(slave, TCSANOW, &attributes)
        }
    }

    var slaveHandle: FileHandle {
        FileHandle(fileDescriptor: slave, closeOnDealloc: false)
    }

    func closeSlave() {
        lock.withLock {
            guard slaveIsOpen else { return }
            slaveIsOpen = false
            close(slave)
        }
    }

    func beginReading(
        onOutput: @escaping @Sendable (Data) -> Void,
        onEnd: @escaping @Sendable () -> Void
    ) {
        let descriptor = master
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.readChunkSize)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .global(qos: .utility))
        source.setEventHandler {
            let count = read(descriptor, buffer, Self.readChunkSize)
            if count > 0 {
                onOutput(Data(bytes: buffer, count: count))
                return
            }
            if count < 0 && (errno == EINTR || errno == EAGAIN) {
                return
            }
            source.cancel()
        }
        source.setCancelHandler { [weak self] in
            buffer.deallocate()
            self?.closeMaster()
            onEnd()
        }
        lock.withLock { self.source = source }
        source.resume()
    }

    func write(_ data: Data) throws {
        try lock.withLock {
            guard masterIsOpen else { throw ChildProcessError.terminalClosed }
            try data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var offset = 0
                while offset < raw.count {
                    let written = Darwin.write(master, base + offset, raw.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        throw ChildProcessError.writeFailed(errno)
                    }
                    offset += written
                }
            }
        }
    }

    func shutDown() {
        closeSlave()
        let pending = lock.withLock { source }
        if let pending {
            pending.cancel()
        } else {
            closeMaster()
        }
    }

    private func closeMaster() {
        lock.withLock {
            guard masterIsOpen else { return }
            masterIsOpen = false
            close(master)
        }
    }
}
