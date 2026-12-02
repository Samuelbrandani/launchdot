public protocol SessionNotificationSink: AnyObject, Sendable {
    @MainActor func notify(_ kinds: [NotificationKind], for session: RunSession)
}
