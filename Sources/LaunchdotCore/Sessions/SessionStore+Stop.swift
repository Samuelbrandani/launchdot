import Foundation

extension SessionStore {
    public var liveSessions: [RunSession] {
        sessions.filter { $0.status.isLive }
    }

    public func stopAll() async {
        await stop(liveSessions)
    }

    public func stop(_ sessionsToStop: [RunSession]) async {
        await withTaskGroup(of: Void.self) { group in
            for session in sessionsToStop {
                group.addTask { await self.stop(session) }
            }
        }
    }
}
