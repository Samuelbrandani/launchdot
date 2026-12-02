import LaunchdotCore
import SwiftUI

private enum RowAction {
    case reload
    case restart
    case stop
    case openLog
    case openURL
    case dismiss

    var symbol: String {
        switch self {
        case .reload: return "bolt.fill"
        case .restart: return "arrow.clockwise"
        case .stop: return "stop.fill"
        case .openLog: return "doc.text"
        case .openURL: return "safari"
        case .dismiss: return "xmark"
        }
    }

    var help: String {
        switch self {
        case .reload: return "Hot reload"
        case .restart: return "Hot restart"
        case .stop: return "Stop"
        case .openLog: return "Open log in terminal"
        case .openURL: return "Open in browser"
        case .dismiss: return "Dismiss"
        }
    }
}

private extension RunStatus {
    var label: String {
        switch self {
        case .starting: return "Starting"
        case .building: return "Building"
        case .running: return "Running"
        case .reloading: return "Reloading"
        case .stopped: return "Stopped"
        case .failed: return "Failed"
        }
    }
}

@MainActor
public struct SessionsSectionView: View {
    private let model: AppModel
    @State private var actions: SessionActions

    public init(model: AppModel) {
        self.model = model
        _actions = State(initialValue: SessionActions(model: model))
    }

    public var body: some View {
        let sessions = model.sessions.sessions
        VStack(alignment: .leading, spacing: 6) {
            if sessions.isEmpty {
                Text("No sessions running")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(SessionGrouping.projectsOfferingReloadAll(sessions)) { project in
                    Button("Reload all in \(project.name)") { actions.reloadAll(project) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .medium))
                }
                LazyVStack(spacing: 2) {
                    ForEach(sessions) { session in
                        SessionRowView(model: model, session: session, isActive: model.activeSessionID == session.id, actions: actions)
                    }
                }
            }
            if let error = actions.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(SessionPalette.eclipse)
            }
        }
    }
}

private struct SessionRowView: View {
    let model: AppModel
    let session: RunSession
    let isActive: Bool
    let actions: SessionActions

    var body: some View {
        HStack(spacing: 8) {
            SessionStatusGlyph(phase: MoonPhase.aggregate([session.status]), label: session.status.label)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text("\(session.target.name) · \(session.device.name)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            trailingStatus
            actionButtons
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(isActive ? SessionPalette.selection : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { actions.select(session) }
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if session.status.isLive {
            VStack(alignment: .trailing, spacing: 1) {
                Text(session.startedAt, style: .timer)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                SessionMemoryLabel(model: model, sessionID: session.id)
                if let lastReload = session.lastReload {
                    HStack(spacing: 2) {
                        Image(systemName: RowAction.reload.symbol)
                        Text(ReloadText.describe(lastReload))
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(SessionPalette.wax)
                }
            }
        } else if session.status == .failed, let summary = session.failureSummary {
            Text(summary)
                .font(.system(size: 11))
                .foregroundStyle(SessionPalette.eclipse)
                .lineLimit(1)
        } else {
            Text(session.status.label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            button(.reload, enabled: session.status.canReload) { actions.reload(session) }
            button(.restart, enabled: session.status.canReload) { actions.restart(session) }
            button(.stop, enabled: session.status.isLive) { actions.stop(session) }
            button(.openLog, enabled: session.logFileURL != nil) { actions.openLog(session) }
            if session.webURL != nil {
                button(.openURL, enabled: true) { actions.openURL(session) }
            }
            if !session.status.isLive {
                button(.dismiss, enabled: true) { actions.dismiss(session) }
            }
        }
    }

    private func button(_ action: RowAction, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: action.symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(action.help)
        .accessibilityLabel(action.help)
    }
}
