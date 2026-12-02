import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case projects
    case display
    case shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .projects: "Projects"
        case .display: "Display"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .projects: "folder"
        case .display: "display"
        case .shortcuts: "keyboard"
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
        }
    }
}
