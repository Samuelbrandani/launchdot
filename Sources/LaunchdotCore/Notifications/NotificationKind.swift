import Foundation

public enum NotificationKind: String, Codable, CaseIterable, Sendable {
    case buildFinished
    case buildFailed
    case sessionExited
    case deviceDisconnected
}

public enum NotificationTrigger {
    private static let buildStatuses: Set<RunStatus> = [.starting, .building]

    public static func kind(for event: RunEvent, previousStatus: RunStatus, userRequestedStop: Bool) -> NotificationKind? {
        switch event {
        case .started:
            return buildStatuses.contains(previousStatus) ? .buildFinished : nil
        case .failed:
            if previousStatus == .failed { return nil }
            return buildStatuses.contains(previousStatus) ? .buildFailed : .sessionExited
        case .exited:
            if userRequestedStop || previousStatus == .failed || previousStatus == .stopped { return nil }
            return .sessionExited
        case .log, .progress, .reloaded:
            return nil
        }
    }
}

public enum NotificationPolicy {
    public static func shouldDeliver(_ kind: NotificationKind, enabled: Set<NotificationKind>, panelOpen: Bool) -> Bool {
        guard enabled.contains(kind) else { return false }
        if kind == .buildFinished { return !panelOpen }
        return true
    }
}

public struct SessionNotification: Equatable, Sendable {
    public let kind: NotificationKind
    public let sessionID: UUID
    public let title: String
    public let body: String

    public var identifier: String { "\(kind.rawValue)-\(sessionID.uuidString)" }

    public static func make(
        kind: NotificationKind,
        sessionID: UUID,
        projectName: String,
        targetName: String,
        deviceName: String,
        detail: String?
    ) -> SessionNotification {
        let description = "\(projectName) · \(targetName) on \(deviceName)"
        let body = detail.map { "\(description): \($0)" } ?? description
        return SessionNotification(kind: kind, sessionID: sessionID, title: title(for: kind), body: body)
    }

    private static func title(for kind: NotificationKind) -> String {
        switch kind {
        case .buildFinished: return "Build finished"
        case .buildFailed: return "Build failed"
        case .sessionExited: return "Session exited"
        case .deviceDisconnected: return "Device disconnected"
        }
    }
}
