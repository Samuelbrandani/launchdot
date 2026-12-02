import Darwin
import Dispatch
import Foundation

public protocol ControlHandler: Sendable {
    func handle(_ request: ControlRequest) async -> ControlResponse
}

public actor ControlServer {
    private static let backlog: Int32 = 16

    private let socketURL: URL
    private let handler: any ControlHandler
    private let idleTimeoutSeconds: Int
    private var acceptSource: DispatchSourceRead?
    private var connections: [UUID: SocketConnection] = [:]

    public init(socketURL: URL, handler: any ControlHandler, idleTimeoutSeconds: Int = 30) {
        self.socketURL = socketURL
        self.handler = handler
        self.idleTimeoutSeconds = idleTimeoutSeconds
    }

    public func start() throws {
        guard acceptSource == nil else { return }
        let path = socketURL.path
        let address = try SocketAddress.make(path: path)
        try Self.prepareDirectory(socketURL.deletingLastPathComponent())
        try Self.removeStaleSocket(at: path)
        let descriptor = try SocketFactory.makeStreamSocket()
        var didBind = false
        do {
            let bound = SocketAddress.withSockaddr(address) { Darwin.bind(descriptor, $0, $1) }
            guard bound == 0 else { throw SocketError.system(operation: .bind, code: errno) }
            didBind = true
            guard Darwin.chmod(path, 0o600) == 0 else { throw SocketError.system(operation: .chmod, code: errno) }
            guard Darwin.listen(descriptor, Self.backlog) == 0 else { throw SocketError.system(operation: .listen, code: errno) }
            try SocketFactory.setBlocking(descriptor, false)
        } catch {
            Darwin.close(descriptor)
            if didBind { Darwin.unlink(path) }
            throw error
        }
        let source = DispatchSource.makeReadSource(
            fileDescriptor: descriptor,
            queue: DispatchQueue(label: "launchdot.control.accept")
        )
        source.setEventHandler { [weak self] in
            while true {
                let client = Darwin.accept(descriptor, nil, nil)
                if client < 0 { return }
                guard let server = self else {
                    Darwin.close(client)
                    return
                }
                Task { await server.adopt(client) }
            }
        }
        source.setCancelHandler {
            Darwin.close(descriptor)
        }
        acceptSource = source
        source.resume()
    }

    public func stop() {
        guard let source = acceptSource else { return }
        acceptSource = nil
        source.cancel()
        Darwin.unlink(socketURL.path)
        for connection in connections.values {
            connection.close()
        }
        connections.removeAll()
    }

    private func adopt(_ descriptor: Int32) {
        do {
            try SocketFactory.harden(descriptor)
            try SocketFactory.setBlocking(descriptor, true)
            try SocketFactory.setReceiveTimeout(descriptor, seconds: idleTimeoutSeconds)
        } catch {
            Darwin.close(descriptor)
            return
        }
        let connection = SocketConnection(descriptor: descriptor)
        let identifier = UUID()
        connections[identifier] = connection
        let handler = self.handler
        Task {
            await Self.serve(connection, handler: handler)
            connection.close()
            self.release(identifier)
        }
    }

    private func release(_ identifier: UUID) {
        connections.removeValue(forKey: identifier)
    }

    private static func serve(_ connection: SocketConnection, handler: any ControlHandler) async {
        do {
            while let line = try await connection.readLine() {
                if line.isEmpty { continue }
                let response = await respond(to: line, handler: handler)
                try await connection.write(try ControlCodec.encodeLine(response))
            }
        } catch {
            return
        }
    }

    private static func respond(to line: String, handler: any ControlHandler) async -> ControlResponse {
        guard let request = try? ControlCodec.decode(ControlRequest.self, from: line) else {
            return .failure(ControlError(.invalidRequest, "The request is not a valid control request."))
        }
        return await handler.handle(request)
    }

    private static func prepareDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    private static func removeStaleSocket(at path: String) throws {
        var info = stat()
        guard Darwin.lstat(path, &info) == 0 else {
            if errno == ENOENT { return }
            throw SocketError.system(operation: .stat, code: errno)
        }
        guard (info.st_mode & S_IFMT) == S_IFSOCK else {
            throw SocketError.pathOccupied(path)
        }
        switch Result(catching: { try SocketConnection.connect(to: path, receiveTimeoutSeconds: 1) }) {
        case .success(let probe):
            probe.close()
            throw SocketError.alreadyRunning
        case .failure(let error):
            guard
                let socketError = error as? SocketError,
                case .system(operation: .connect, code: let code) = socketError,
                code == ECONNREFUSED || code == ENOENT
            else { throw error }
        }
        Darwin.unlink(path)
    }
}
