@MainActor
public enum SessionGrouping {
    public static func projectsOfferingReloadAll(_ sessions: [RunSession]) -> [Project] {
        var order: [Project] = []
        var counts: [Project: Int] = [:]
        for session in sessions where session.status.isLive {
            if counts[session.project] == nil {
                order.append(session.project)
            }
            counts[session.project, default: 0] += 1
        }
        return order.filter { counts[$0, default: 0] > 1 }
    }

    public static func reloadableSessions(of project: Project, in sessions: [RunSession]) -> [RunSession] {
        sessions.filter { $0.project == project && $0.status.canReload }
    }
}
