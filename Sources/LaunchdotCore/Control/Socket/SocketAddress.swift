import Darwin
import Foundation

enum SocketAddress {
    static func make(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else {
            throw SocketError.pathTooLong(length: bytes.count, limit: capacity - 1)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { destination in
            destination.copyBytes(from: bytes)
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    static func withSockaddr<Output>(
        _ address: sockaddr_un,
        _ body: (UnsafePointer<sockaddr>, socklen_t) -> Output
    ) -> Output {
        var copy = address
        return withUnsafePointer(to: &copy) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { base in
                body(base, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}

enum SocketFactory {
    static func makeStreamSocket() throws -> Int32 {
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw SocketError.system(operation: .socket, code: errno)
        }
        do {
            try harden(descriptor)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
        return descriptor
    }

    static func harden(_ descriptor: Int32) throws {
        var enabled: Int32 = 1
        guard setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw SocketError.system(operation: .setsockopt, code: errno)
        }
        guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0 else {
            throw SocketError.system(operation: .fcntl, code: errno)
        }
    }

    static func setReceiveTimeout(_ descriptor: Int32, seconds: Int) throws {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        guard setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
            throw SocketError.system(operation: .setsockopt, code: errno)
        }
    }

    static func setBlocking(_ descriptor: Int32, _ blocking: Bool) throws {
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0 else {
            throw SocketError.system(operation: .fcntl, code: errno)
        }
        let updated = blocking ? flags & ~O_NONBLOCK : flags | O_NONBLOCK
        guard fcntl(descriptor, F_SETFL, updated) == 0 else {
            throw SocketError.system(operation: .fcntl, code: errno)
        }
    }
}
