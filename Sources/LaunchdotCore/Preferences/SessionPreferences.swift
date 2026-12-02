public enum SessionPreferences {
    public static let terminalApp = PreferenceKey<TerminalApp>(name: "session.terminalApp", defaultValue: .terminal)
    public static let enabledNotifications = PreferenceKey<Set<NotificationKind>>(
        name: "session.enabledNotifications",
        defaultValue: Set(NotificationKind.allCases)
    )
}
