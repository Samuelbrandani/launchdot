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
    private let isRequestedOpen: Bool
    @State private var hasAppeared = false

    public init(model: AppModel, isOpen: Bool = true) {
        self.model = model
        isRequestedOpen = isOpen
    }

    private var isOpen: Bool {
        isRequestedOpen && hasAppeared
    }

    private var shape: PanelRevealShape {
        PanelRevealShape(progress: PanelReveal.progress(isOpen: isOpen, reduceMotion: model.reduceMotion), edge: model.edge)
    }

    private var selectedProjectName: String? {
        model.projects.first { $0.id == model.selection.projectID }?.project.name
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: ChromeMetrics.panelSpacing) {
                    header
                        .panelSectionReveal(index: 0, isOpen: isOpen, reduceMotion: model.reduceMotion)
                    ForEach(Array(PanelSection.allCases.enumerated()), id: \.element) { index, section in
                        sectionView(section)
                            .panelSectionReveal(index: index + 1, isOpen: isOpen, reduceMotion: model.reduceMotion)
                    }
                }
                .padding(ChromeMetrics.panelPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
                .panelSectionReveal(index: PanelSection.allCases.count + 1, isOpen: isOpen, reduceMotion: model.reduceMotion)
        }
        .font(Typography.font(.body))
        .foregroundStyle(Palette.moonlight.color)
        .chromeSurface(shape, opacity: SurfaceOpacity.panel, shadow: .panel)
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(MotionPolicy.treatment(for: .panelOpen, reduceMotion: model.reduceMotion).animation) {
                hasAppeared = true
            }
        }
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
