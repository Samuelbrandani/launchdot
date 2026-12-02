import Darwin
import Foundation

public protocol ControlTransport: Sendable {
    func send(_ request: ControlRequest) async throws -> ControlResponse
}

public enum ControlClientError: Error, Equatable, Sendable {
    case appNotRunning
    case emptyResponse
    case malformedResponse
}

extension ControlClientError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .appNotRunning: return "Launchdot is not running."
        case .emptyResponse: return "Launchdot closed the connection without answering."
        case .malformedResponse: return "Launchdot sent a response this version cannot read."
        }
    }
}

public struct ControlClient: ControlTransport {
    private let socketURL: URL
    private let timeoutSeconds: Int

    public init(socketURL: URL, timeoutSeconds: Int = 120) {
        self.socketURL = socketURL
        self.timeoutSeconds = timeoutSeconds
    }

    public func send(_ request: ControlRequest) async throws -> ControlResponse {
        let line = try ControlCodec.encodeLine(request)
        let path = socketURL.path
        let timeout = timeoutSeconds
        let reply: String? = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try Self.exchange(path: path, line: line, timeout: timeout) })
            }
        }
        guard let reply else { throw ControlClientError.emptyResponse }
        do {
            return try ControlCodec.decode(ControlResponse.self, from: reply)
        } catch {
            throw ControlClientError.malformedResponse
        }
    }

    private static func exchange(path: String, line: String, timeout: Int) throws -> String? {
        let connection = try connect(path: path, timeout: timeout)
        defer { connection.close() }
        try connection.writeBlocking(line)
        return try connection.readLineBlocking()
    }

    private static func connect(path: String, timeout: Int) throws -> SocketConnection {
        do {
            return try SocketConnection.connect(to: path, receiveTimeoutSeconds: timeout)
        } catch SocketError.system(operation: .connect, code: let code) where code == ENOENT || code == ECONNREFUSED {
            throw ControlClientError.appNotRunning
        }
    }
}
