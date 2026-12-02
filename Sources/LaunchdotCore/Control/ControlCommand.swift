public enum ControlCommand: String, Codable, CaseIterable, Sendable {
    case listProjects = "list_projects"
    case listDevices = "list_devices"
    case listSessions = "list_sessions"
    case run
    case hotReload = "hot_reload"
    case hotRestart = "hot_restart"
    case stop
    case readLog = "read_log"
    case screenshot
    case openDeepLink = "open_deep_link"
    case bootDevice = "boot_device"
}

public enum ControlLimits {
    public static let maxLogLines = 2_000
    public static let defaultLogLines = 200
    public static let maxMessageBytes = 16 * 1024 * 1024

    public static func clampedLogLines(_ requested: Int?) -> Int {
        min(max(requested ?? defaultLogLines, 1), maxLogLines)
    }
}
