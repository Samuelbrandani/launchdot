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
    private static let writeReadinessPollMilliseconds: Int32 = 50

    private let master: Int32
    private let slave: Int32
    private let lock = NSLock()
    private let writeLock = NSLock()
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
        _ = fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK)
        var attributes = termios()
        if tcgetattr(slave, &attributes) == 0 {
            attributes.c_lflag &= ~tcflag_t(ECHO)
            _ = tcsetattr(slave, TCSANOW, &attributes)
        }
    }

    deinit {
        if slaveIsOpen {
            close(slave)
        }
        if masterIsOpen {
            close(master)
        }
    }

    var masterDescriptor: Int32 { master }

    var slaveDescriptor: Int32 { slave }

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
        source.setCancelHandler {
            buffer.deallocate()
            self.closeMaster()
            onEnd()
        }
        lock.withLock { self.source = source }
        source.resume()
    }

    func write(_ data: Data) throws {
        try writeLock.withLock {
            try data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var offset = 0
                while offset < raw.count {
                    offset += try writeAvailable(from: base + offset, count: raw.count - offset)
                    if offset < raw.count {
                        waitUntilWritable()
                    }
                }
            }
        }
    }

    private func writeAvailable(from pointer: UnsafeRawPointer, count: Int) throws -> Int {
        try lock.withLock {
            guard masterIsOpen else { throw ChildProcessError.terminalClosed }
            while true {
                let written = Darwin.write(master, pointer, count)
                if written >= 0 { return written }
                if errno == EINTR { continue }
                if errno == EAGAIN { return 0 }
                throw ChildProcessError.writeFailed(errno)
            }
        }
    }

    private func waitUntilWritable() {
        var descriptor = pollfd(fd: master, events: Int16(POLLOUT), revents: 0)
        _ = poll(&descriptor, 1, Self.writeReadinessPollMilliseconds)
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
