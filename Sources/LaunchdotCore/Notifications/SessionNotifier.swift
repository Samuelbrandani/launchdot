import Foundation

@MainActor
public final class SessionNotifier: SessionNotificationSink {
    private let delivery: any NotificationDelivering
    private let enabledKinds: @MainActor () -> Set<NotificationKind>
    public var panelOpen: @MainActor () -> Bool = { false }

    public init(delivery: any NotificationDelivering, enabledKinds: @escaping @MainActor () -> Set<NotificationKind>) {
        self.delivery = delivery
        self.enabledKinds = enabledKinds
    }

    public func notify(_ kinds: [NotificationKind], for session: RunSession) {
        for kind in kinds {
            post(kind, for: session, detail: detail(for: kind, session: session))
        }
    }

    public func deviceDisconnected(for session: RunSession) {
        post(.deviceDisconnected, for: session, detail: nil)
    }

    private func detail(for kind: NotificationKind, session: RunSession) -> String? {
        switch kind {
        case .buildFailed, .sessionExited: return session.failureSummary
        case .buildFinished, .deviceDisconnected: return nil
        }
    }

    private func post(_ kind: NotificationKind, for session: RunSession, detail: String?) {
        guard NotificationPolicy.shouldDeliver(kind, enabled: enabledKinds(), panelOpen: panelOpen()) else { return }
        let notification = SessionNotification.make(
            kind: kind,
            sessionID: session.id,
            projectName: session.project.name,
            targetName: session.target.name,
            deviceName: session.device.name,
            detail: detail
        )
        let delivery = delivery
        Task { await delivery.deliver(notification) }
    }
}
