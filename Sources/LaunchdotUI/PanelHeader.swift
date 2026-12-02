public enum PanelHeader {
    public static let fallbackTitle = "launchdot"

    public static func title(projectName: String?) -> String {
        guard let projectName, !projectName.isEmpty else { return fallbackTitle }
        return projectName
    }

    public static func sessionCount(_ count: Int) -> String {
        switch count {
        case 0: return "No sessions"
        case 1: return "1 session"
        default: return "\(count) sessions"
        }
    }
}
