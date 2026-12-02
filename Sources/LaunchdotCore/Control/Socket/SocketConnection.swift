import Darwin
import Foundation

final class SocketConnection: @unchecked Sendable {
    private static let chunkSize = 65_536

    private let descriptor: Int32
    private let maxMessageBytes: Int
    private let readQueue: DispatchQueue
    private let writeQueue: DispatchQueue
    private let stateLock = NSLock()
    private var closed = false
    private var descriptorReleased = false
    private var operationsInFlight = 0
    private var splitter = LineSplitter()
    private var pendingLines: [String] = []
    private var bytesSinceLastLine = 0

    init(descriptor: Int32, maxMessageBytes: Int = ControlLimits.maxMessageBytes) {
        self.descriptor = descriptor
        self.maxMessageBytes = maxMessageBytes
        readQueue = DispatchQueue(label: "launchdot.control.connection.\(descriptor).read")
        writeQueue = DispatchQueue(label: "launchdot.control.connection.\(descriptor).write")
    }

    deinit {
        if !descriptorReleased {
            Darwin.close(descriptor)
        }
    }

    static func connect(to path: String, receiveTimeoutSeconds: Int) throws -> SocketConnection {
        let address = try SocketAddress.make(path: path)
        let descriptor = try SocketFactory.makeStreamSocket()
        let result = SocketAddress.withSockaddr(address) { Darwin.connect(descriptor, $0, $1) }
        guard result == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw SocketError.system(operation: .connect, code: code)
        }
        do {
            try SocketFactory.setReceiveTimeout(descriptor, seconds: receiveTimeoutSeconds)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
        return SocketConnection(descriptor: descriptor)
    }

    private var isClosed: Bool {
        stateLock.withLock { closed }
    }

    private func beginOperation() -> Bool {
        stateLock.withLock {
            guard !closed else { return false }
            operationsInFlight += 1
            return true
        }
    }

    private func endOperation() {
        let shouldRelease = stateLock.withLock {
            operationsInFlight -= 1
            return claimDescriptorRelease()
        }
        if shouldRelease {
            Darwin.close(descriptor)
        }
    }

    private func claimDescriptorRelease() -> Bool {
        guard closed, operationsInFlight == 0, !descriptorReleased else { return false }
        descriptorReleased = true
        return true
    }

    func readLineBlocking() throws -> String? {
        if !pendingLines.isEmpty {
            return pendingLines.removeFirst()
        }
        guard beginOperation() else { return nil }
        defer { endOperation() }
        while pendingLines.isEmpty {
            guard !isClosed else { return nil }
            var chunk = [UInt8](repeating: 0, count: Self.chunkSize)
            let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                if code == EAGAIN || code == EWOULDBLOCK { throw SocketError.timedOut }
                throw SocketError.system(operation: .read, code: code)
            }
            if count == 0 {
                pendingLines = splitter.flush()
                guard !pendingLines.isEmpty else { return nil }
                break
            }
            pendingLines = splitter.append(Data(chunk[0..<count]))
            if pendingLines.isEmpty {
                bytesSinceLastLine += count
                if bytesSinceLastLine > maxMessageBytes { throw SocketError.messageTooLarge }
            } else {
                bytesSinceLastLine = 0
            }
        }
        return pendingLines.removeFirst()
    }

    func writeBlocking(_ line: String) throws {
        guard beginOperation() else { throw SocketError.closed }
        defer { endOperation() }
        let bytes = Array(line.utf8)
        var offset = 0
        while offset < bytes.count {
            guard !isClosed else { throw SocketError.closed }
            let written = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress! + offset, bytes.count - offset) }
            if written < 0 {
                let code = errno
                if code == EINTR { continue }
                throw SocketError.system(operation: .write, code: code)
            }
            offset += written
        }
    }

    func readLine() async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            readQueue.async {
                continuation.resume(with: Result { try self.readLineBlocking() })
            }
        }
    }

    func write(_ line: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            writeQueue.async {
                continuation.resume(with: Result { try self.writeBlocking(line) })
            }
        }
    }

    func close() {
        let shouldRelease = stateLock.withLock {
            guard !closed else { return false }
            closed = true
            Darwin.shutdown(descriptor, SHUT_RDWR)
            return claimDescriptorRelease()
        }
        if shouldRelease {
            Darwin.close(descriptor)
        }
    }
}
