import Foundation
import LaunchdotCore

public struct PillSessionInfo: Equatable, Sendable {
    public let targetName: String
    public let deviceName: String
    public let status: RunStatus
    public let lastReload: Duration?
    public let failureSummary: String?

    public init(targetName: String, deviceName: String, status: RunStatus, lastReload: Duration?, failureSummary: String?) {
        self.targetName = targetName
        self.deviceName = deviceName
        self.status = status
        self.lastReload = lastReload
        self.failureSummary = failureSummary
    }
}

public struct PillLastRunInfo: Equatable, Sendable {
    public let projectName: String
    public let targetName: String
    public let deviceName: String

    public init(projectName: String, targetName: String, deviceName: String) {
        self.projectName = projectName
        self.targetName = targetName
        self.deviceName = deviceName
    }
}

public enum DurationFormatter {
    private static let attosecondsPerMillisecond: Int64 = 1_000_000_000_000_000

    public static func short(_ duration: Duration) -> String {
        let components = duration.components
        let milliseconds = components.seconds * 1_000 + components.attoseconds / attosecondsPerMillisecond
        if milliseconds < 1_000 {
            return "\(milliseconds)ms"
        }
        return String(format: "%.1fs", Double(milliseconds) / 1_000)
    }
}

public enum ReloadText {
    public static let sent = "sent"

    public static func describe(_ duration: Duration) -> String {
        duration == .zero ? sent : DurationFormatter.short(duration)
    }
}

public struct PillContent: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case session
        case runLast
        case empty
    }

    public let mode: Mode
    public let title: String
    public let reloadText: String?
    public let canReload: Bool
    public let canStop: Bool
    public let showsRun: Bool

    public static func make(session: PillSessionInfo?, lastRun: PillLastRunInfo?) -> PillContent {
        if let session {
            return makeSession(session)
        }
        if let lastRun {
            return PillContent(
                mode: .runLast,
                title: "\(lastRun.projectName) · \(lastRun.targetName) · \(lastRun.deviceName)",
                reloadText: nil,
                canReload: false,
                canStop: false,
                showsRun: true
            )
        }
        return PillContent(mode: .empty, title: "Pick a project", reloadText: nil, canReload: false, canStop: false, showsRun: false)
    }

    private static func makeSession(_ session: PillSessionInfo) -> PillContent {
        let isFailed = session.status == .failed
        let title = isFailed
            ? firstLine(of: session.failureSummary) ?? "Run failed"
            : "\(session.deviceName) · \(session.targetName)"
        return PillContent(
            mode: .session,
            title: title,
            reloadText: isFailed ? nil : session.lastReload.map(ReloadText.describe),
            canReload: session.status == .running,
            canStop: isActive(session.status),
            showsRun: session.status == .failed || session.status == .stopped
        )
    }

    private static func isActive(_ status: RunStatus) -> Bool {
        switch status {
        case .starting, .building, .running, .reloading: return true
        case .stopped, .failed: return false
        }
    }

    private static func firstLine(of text: String?) -> String? {
        text?.split(whereSeparator: \.isNewline).first.map(String.init)
    }
}
