import Darwin
import Foundation

public enum SocketOperation: String, Sendable {
    case socket, bind, listen, accept, connect, read, write, chmod, fcntl, setsockopt, stat
}

public enum SocketError: Error, Equatable, Sendable {
    case pathTooLong(length: Int, limit: Int)
    case alreadyRunning
    case pathOccupied(String)
    case system(operation: SocketOperation, code: Int32)
    case messageTooLarge
    case timedOut
    case closed
}

extension SocketError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .pathTooLong(let length, let limit):
            return "The socket path is \(length) bytes; the limit is \(limit)."
        case .alreadyRunning:
            return "Launchdot is already listening on this socket."
        case .pathOccupied(let path):
            return "\(path) exists and is not a socket."
        case .system(let operation, let code):
            return "\(operation.rawValue) failed: \(String(cString: strerror(code)))."
        case .messageTooLarge:
            return "The message exceeds the size limit."
        case .timedOut:
            return "Timed out waiting for Launchdot."
        case .closed:
            return "The connection is closed."
        }
    }
}
