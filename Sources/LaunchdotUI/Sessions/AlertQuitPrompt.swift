import AppKit
import LaunchdotCore

enum QuitPromptButton: String {
    case stopSessions = "Stop sessions"
    case keepRunning = "Keep running"
}

@MainActor
public struct AlertQuitPrompt: QuitPrompting {
    public init() {}

    public func choose(liveSessionCount: Int) -> QuitChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = liveSessionCount == 1
            ? "1 session is still running"
            : "\(liveSessionCount) sessions are still running"
        alert.informativeText = "Keep running leaves Flutter apps running without Launchdot, with no hot reload; stop them later from Processes. Expo, React Native, Vite and other command sessions always stop."
        alert.addButton(withTitle: QuitPromptButton.stopSessions.rawValue)
        alert.addButton(withTitle: QuitPromptButton.keepRunning.rawValue)
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? .stopSessions : .keepRunning
    }
}
