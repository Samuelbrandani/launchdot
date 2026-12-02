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
    private static let cornerRadius: CGFloat = 14

    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(PanelSection.allCases, id: \.self) { section in
                        sectionView(section)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .background(Palette.night.color)
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .stroke(Palette.muted.color.opacity(0.25), lineWidth: 1)
        )
        .preferredColorScheme(.dark)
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
        HStack(spacing: 16) {
            Button("Settings…") {
                NotificationCenter.default.post(name: .launchdotOpenSettings, object: nil)
            }
            .buttonStyle(.plain)
            .font(Typography.font(.interface, size: 12))
            .foregroundStyle(Palette.muted.color)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .font(Typography.font(.interface, size: 12))
                .foregroundStyle(Palette.muted.color)
        }
        .padding(.horizontal, 16)
        .frame(height: 36)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.muted.color.opacity(0.2)).frame(height: 1)
        }
    }
}
