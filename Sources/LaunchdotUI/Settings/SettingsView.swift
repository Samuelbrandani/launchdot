import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case projects
    case display
    case shortcuts
    case notifications
    case updates
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .projects: "Projects"
        case .display: "Display"
        case .shortcuts: "Shortcuts"
        case .notifications: "Notifications"
        case .updates: "Updates"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .projects: "folder"
        case .display: "display"
        case .shortcuts: "keyboard"
        case .notifications: "bell"
        case .updates: "arrow.down.circle"
        case .diagnostics: "stethoscope"
        }
    }
}

struct SettingsView: View {
    let dependencies: SettingsDependencies
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            ForEach(SettingsTab.allCases) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .frame(width: 640, height: 480)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettingsView(dependencies: dependencies)
        case .projects: ProjectsSettingsView(dependencies: dependencies)
        case .display: DisplaySettingsView(model: dependencies.model)
        case .shortcuts: ShortcutsSettingsView(dependencies: dependencies)
        case .notifications: NotificationsSettingsView(dependencies: dependencies)
        case .updates: UpdatesSettingsView(dependencies: dependencies)
        case .diagnostics: DiagnosticsSettingsView(dependencies: dependencies)
        }
    }
}
