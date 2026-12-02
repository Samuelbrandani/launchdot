import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case display

    var id: String { rawValue }

    var title: String {
        switch self {
        case .display: "Display"
        }
    }

    var symbol: String {
        switch self {
        case .display: "display"
        }
    }
}

struct SettingsView: View {
    let dependencies: SettingsDependencies
    @State private var selection: SettingsTab = .display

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
        case .display: DisplaySettingsView(model: dependencies.model)
        }
    }
}
