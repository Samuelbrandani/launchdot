import AppKit
import SwiftUI

public enum PanelSection: CaseIterable, Sendable {
    case run
    case sessions
    case devices
    case processes
    case log

    var title: String {
        switch self {
        case .run: return "Run"
        case .sessions: return "Sessions"
        case .devices: return "Devices"
        case .processes: return "Processes"
        case .log: return "Log"
        }
    }
}

public struct PanelView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
    }

    private var selectedProjectName: String? {
        model.projects.first { $0.id == model.selection.projectID }?.project.name
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: ChromeMetrics.panelSpacing) {
                    header
                    ForEach(PanelSection.allCases, id: \.self) { section in
                        sectionView(section)
                    }
                }
                .padding(ChromeMetrics.panelPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .font(Typography.font(.body))
        .foregroundStyle(Palette.moonlight.color)
        .chromeSurface(shape, opacity: SurfaceOpacity.panel, shadow: .panel)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChromeMetrics.inlineSpacing) {
            Text(PanelHeader.title(projectName: selectedProjectName))
                .font(Typography.font(.panelTitle))
                .foregroundStyle(Palette.moonlight.color)
                .lineLimit(1)
            Spacer(minLength: ChromeMetrics.inlineSpacing)
            Text(PanelHeader.sessionCount(model.sessions.sessions.count))
                .font(Typography.font(.label))
                .foregroundStyle(Palette.muted.color)
                .contentTransition(.numericText())
                .animation(MotionPolicy.treatment(for: .valueChange, reduceMotion: model.reduceMotion).animation, value: model.sessions.sessions.count)
        }
    }

    @ViewBuilder
    private func sectionView(_ section: PanelSection) -> some View {
        switch section {
        case .run:
            RunSectionView(model: model)
        case .sessions:
            SessionsSectionView(model: model)
        case .devices:
            DevicesSectionView(model: model)
        case .processes:
            ProcessesSectionView(model: model)
        case .log:
            LogSectionView(model: model)
        }
    }

    private var footer: some View {
        HStack(spacing: ChromeMetrics.panelSpacing) {
            Button("Settings…") {
                NotificationCenter.default.post(name: .launchdotOpenSettings, object: nil)
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
        }
        .font(Typography.font(.label))
        .foregroundStyle(Palette.muted.color)
        .padding(.horizontal, ChromeMetrics.panelPadding)
        .frame(height: ChromeMetrics.footerHeight)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.line.color).frame(height: ChromeMetrics.borderWidth)
        }
    }
}
