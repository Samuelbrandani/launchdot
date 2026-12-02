import AppKit
import LaunchdotCore
import Observation

@MainActor
@Observable
final class SessionActions {
    @ObservationIgnored private let model: AppModel
    private(set) var lastError: String?

    init(model: AppModel) {
        self.model = model
    }

    func select(_ session: RunSession) {
        model.activeSessionID = session.id
    }

    func reload(_ session: RunSession) {
        perform { try await self.model.sessions.reload(session) }
    }

    func restart(_ session: RunSession) {
        perform { try await self.model.sessions.restart(session) }
    }

    func stop(_ session: RunSession) {
        Task { await model.sessions.stop(session) }
    }

    func reloadAll(_ project: Project) {
        Task { await model.sessions.reloadAll(in: project) }
    }

    func dismiss(_ session: RunSession) {
        model.sessions.dismiss(session)
        if model.activeSessionID == session.id {
            model.activeSessionID = nil
        }
    }

    func openURL(_ session: RunSession) {
        guard let url = session.webURL else { return }
        NSWorkspace.shared.open(url)
    }

    func openLog(_ session: RunSession) {
        guard let file = session.logFileURL else { return }
        let app = model.preferences.value(for: SessionPreferences.terminalApp)
        let directory = session.project.runDirectory
        Task {
            let failure = await Task.detached(priority: .userInitiated) { () -> String? in
                do {
                    try TerminalLauncher.tail(file, in: app, workingDirectory: directory)
                    return nil
                } catch {
                    return SessionActions.message(for: error)
                }
            }.value
            lastError = failure
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await operation()
                lastError = nil
            } catch {
                lastError = SessionActions.message(for: error)
            }
        }
    }

    private nonisolated static func message(for error: Error) -> String {
        switch error {
        case TerminalLaunchError.executableNotFound(let name):
            return "Could not find \(name)"
        case TerminalLaunchError.launchFailed(let name, let status):
            return "\(name) exited with status \(status)"
        case TerminalLaunchError.noXirpSession:
            return "No running Xirp session to attach the log to"
        case TerminalLaunchError.invalidXirpResponse:
            return "Unexpected answer from the Xirp CLI"
        case FlutterRunError.notRunning:
            return "The session is not running"
        case FlutterRunError.requestFailed(let reason):
            return reason
        case FlutterRunError.processExited:
            return "The session exited"
        default:
            return error.localizedDescription
        }
    }
}
