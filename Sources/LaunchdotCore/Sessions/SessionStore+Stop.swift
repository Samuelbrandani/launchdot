import Foundation

extension SessionStore {
    public var liveSessions: [RunSession] {
        sessions.filter { $0.status.isLive }
    }

    public func stopAll() async {
        let live = liveSessions
        await withTaskGroup(of: Void.self) { group in
            for session in live {
                group.addTask { await self.stop(session) }
            }
        }
    }
}
