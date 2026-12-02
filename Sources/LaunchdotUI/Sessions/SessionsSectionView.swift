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
        case .reload: return "bolt"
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

    var isBuilding: Bool {
        self == .starting || self == .building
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
        VStack(alignment: .leading, spacing: ChromeMetrics.rowSpacing) {
            if sessions.isEmpty {
                Text("No sessions running")
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.muted.color)
            } else {
                ForEach(SessionGrouping.projectsOfferingReloadAll(sessions)) { project in
                    Button("Reload all in \(project.name)") { actions.reloadAll(project) }
                        .buttonStyle(.borderless)
                        .font(Typography.font(.label))
                        .foregroundStyle(Palette.moonlight.color)
                }
                LazyVStack(spacing: ChromeMetrics.rowSpacing) {
                    ForEach(sessions) { session in
                        SessionRowView(model: model, session: session, isActive: model.activeSessionID == session.id, actions: actions)
                            .transition(.chrome(ChromeTransition.rowKind(reduceMotion: model.reduceMotion), anchor: .top))
                    }
                }
                .animation(MotionPolicy.treatment(for: .rowChange, reduceMotion: model.reduceMotion).animation, value: sessions.map(\.id))
            }
            if let error = actions.lastError {
                Text(error)
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.eclipse.color)
            }
        }
    }
}

private struct SessionRowView: View {
    let model: AppModel
    let session: RunSession
    let isActive: Bool
    let actions: SessionActions

    private var rowShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
    }

    private var phase: MoonPhase {
        MoonPhase.aggregate(samples: [MoonPhaseSample(status: session.status, progress: session.buildProgress)])
    }

    var body: some View {
        HStack(spacing: ChromeMetrics.rowGap) {
            MoonGlyphView(phase: phase, label: session.status.label)
            VStack(alignment: .leading, spacing: 0) {
                Text(SessionRowText.title(deviceName: session.device.name))
                    .font(Typography.font(.body))
                    .foregroundStyle(Palette.moonlight.color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(session.device.name)
                Text(SessionRowText.subtitle(projectName: session.project.name, targetName: session.target.name))
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.muted.color)
                    .lineLimit(1)
            }
            Spacer(minLength: ChromeMetrics.inlineSpacing)
            trailingStatus
            actionButtons
        }
        .padding(.horizontal, ChromeMetrics.rowHorizontalPadding)
        .padding(.vertical, ChromeMetrics.rowVerticalPadding)
        .background(rowShape.fill(SurfacePalette.row.color))
        .overlay(rowShape.stroke(Palette.moonlight.color(opacity: isActive ? SurfaceOpacity.activeRowStroke : 0), lineWidth: ChromeMetrics.borderWidth))
        .contentShape(rowShape)
        .onTapGesture { actions.select(session) }
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if session.status.isBuilding {
            Text(session.status.label.lowercased())
                .font(Typography.font(.rowMetric))
                .foregroundStyle(Palette.wax.color)
        } else if session.status.isLive {
            VStack(alignment: .trailing, spacing: 0) {
                Text(session.startedAt, style: .timer)
                    .font(Typography.font(.rowMetric))
                    .foregroundStyle(Palette.muted.color)
                SessionMemoryLabel(model: model, sessionID: session.id)
                if let lastReload = session.lastReload {
                    Text(ReloadText.describe(lastReload))
                        .font(Typography.font(.rowMetric))
                        .foregroundStyle(Palette.wax.color)
                        .contentTransition(.numericText())
                }
            }
        } else if session.status == .failed, let summary = session.failureSummary {
            Text(summary)
                .font(Typography.font(.label))
                .foregroundStyle(Palette.eclipse.color)
                .lineLimit(1)
        } else {
            Text(session.status.label)
                .font(Typography.font(.label))
                .foregroundStyle(Palette.muted.color)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 0) {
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
                .font(Typography.font(.label))
        }
        .buttonStyle(.chrome(.quiet, shape: .compact))
        .disabled(!enabled)
        .help(action.help)
        .accessibilityLabel(action.help)
    }
}
