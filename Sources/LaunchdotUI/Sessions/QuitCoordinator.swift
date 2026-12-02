import AppKit
import LaunchdotCore

@MainActor
public final class QuitCoordinator {
    private let flow: QuitFlow

    public init(sessions: SessionStore, prompt: any QuitPrompting) {
        flow = QuitFlow(sessions: sessions, prompt: prompt)
    }

    public func reply(for application: NSApplication) -> NSApplication.TerminateReply {
        let outcome = flow.begin {
            application.reply(toApplicationShouldTerminate: true)
        }
        switch outcome {
        case .terminateNow: return .terminateNow
        case .stopThenTerminate: return .terminateLater
        }
    }
}
