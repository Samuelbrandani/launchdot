import Foundation

public protocol ProcessBackedHandle: AnyObject, Sendable {
    var processIdentifier: Int32 { get }
}

extension FlutterRunHandle: ProcessBackedHandle {}

extension CommandRunHandle: ProcessBackedHandle {}

extension RunSession {
    var processIdentifier: Int32? {
        (handle as? any ProcessBackedHandle)?.processIdentifier
    }
}

extension SessionStore {
    public var processRoots: [UUID: Int32] {
        var roots: [UUID: Int32] = [:]
        for session in sessions where ActivityPolicy.isActive(session.status) {
            if let pid = session.processIdentifier, pid > 0 {
                roots[session.id] = pid
            }
        }
        return roots
    }
}
