import AppKit
import LaunchdotCore
import SwiftUI

enum FolderPicker {
    @MainActor
    static func pick(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = message
        panel.prompt = "Add"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension TerminalApp {
    var title: String {
        switch self {
        case .terminal: "Terminal"
        case .iterm: "iTerm"
        case .ghostty: "Ghostty"
        case .xirp: "Xirp"
        }
    }
}

@MainActor
final class GeneralSettingsModel: ObservableObject {
    @Published private(set) var roots: [URL]
    @Published private(set) var depth: Int
    private let preferences: PreferencesStore
    private let onScanConfigurationChanged: @MainActor () -> Void

    init(preferences: PreferencesStore, onScanConfigurationChanged: @escaping @MainActor () -> Void) {
        self.preferences = preferences
        self.onScanConfigurationChanged = onScanConfigurationChanged
        roots = preferences.value(for: CorePreferences.scanRoots)
        depth = ScanSettings.clampDepth(preferences.value(for: CorePreferences.scanDepth))
    }

    func addRoot(_ url: URL) {
        commitRoots(ScanSettings.adding(url, to: roots))
    }

    func removeRoot(_ url: URL) {
        commitRoots(ScanSettings.removing(url, from: roots))
    }

    func setDepth(_ value: Int) {
        let clamped = ScanSettings.clampDepth(value)
        guard clamped != depth else { return }
        depth = clamped
        preferences.set(clamped, for: CorePreferences.scanDepth)
        onScanConfigurationChanged()
    }

    private func commitRoots(_ next: [URL]) {
        guard next != roots else { return }
        roots = next
        preferences.set(next, for: CorePreferences.scanRoots)
        onScanConfigurationChanged()
    }
}

private enum ShellVariable: String {
    case path = "PATH"
}

struct GeneralSettingsView: View {
    private let environment: EnvironmentStore
    @State private var searchPath: String?
    @StateObject private var model: GeneralSettingsModel
    @StateObject private var terminal: PreferenceField<TerminalApp>
    @StateObject private var memoryWarning: PreferenceField<Double>
    @ObservedObject private var chrome: ChromeSettings

    init(dependencies: SettingsDependencies) {
        let preferences = dependencies.model.preferences
        environment = dependencies.environment
        _model = StateObject(wrappedValue: GeneralSettingsModel(
            preferences: preferences,
            onScanConfigurationChanged: dependencies.scanConfigurationChanged
        ))
        _terminal = StateObject(wrappedValue: PreferenceField(preferences: preferences, key: SessionPreferences.terminalApp))
        _memoryWarning = StateObject(wrappedValue: PreferenceField(
            preferences: preferences,
            key: ProcessPreferences.memoryWarningFraction
        ))
        chrome = dependencies.commands.chrome
    }

    var body: some View {
        Form {
            Section("Dot and menu bar") {
                Toggle("Show the dot", isOn: Binding(
                    get: { chrome.visibility.showDot },
                    set: { chrome.setShowDot($0) }
                ))
                .disabled(!chrome.visibility.canToggleDot)
                Toggle("Show the menu bar icon", isOn: Binding(
                    get: { chrome.visibility.showStatusItem },
                    set: { chrome.setShowStatusItem($0) }
                ))
                .disabled(!chrome.visibility.canToggleStatusItem)
                Text("The dot and the menu bar icon cannot both be turned off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Project discovery") {
                ForEach(model.roots, id: \.path) { root in
                    HStack {
                        Text(root.path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove") { model.removeRoot(root) }
                    }
                }
                Button("Add Scan Root…") {
                    if let url = FolderPicker.pick(message: "Choose a folder that contains your projects") {
                        model.addRoot(url)
                    }
                }
                Stepper(
                    "Scan depth: \(model.depth)",
                    value: Binding(get: { model.depth }, set: { model.setDepth($0) }),
                    in: ScanSettings.depthRange
                )
            }

            Section("Terminal") {
                Picker("Open logs in", selection: $terminal.value) {
                    ForEach(TerminalApp.allCases, id: \.self) { app in
                        Text(app.title).tag(app)
                    }
                }
            }

            Section("Memory") {
                Stepper(
                    "Warn above \(MemoryWarningSetting.percent(fromFraction: memoryWarning.value))% of physical memory",
                    value: Binding(
                        get: { MemoryWarningSetting.percent(fromFraction: memoryWarning.value) },
                        set: { memoryWarning.value = MemoryWarningSetting.fraction(fromPercent: $0) }
                    ),
                    in: MemoryWarningSetting.percentRange,
                    step: MemoryWarningSetting.percentStep
                )
                Text("Counts Flutter tools, emulators and simulators. The warning appears in the Processes section.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let searchPath {
                CLIInstallSection(installer: .standard(), searchPath: searchPath)
            }
        }
        .formStyle(.grouped)
        .task {
            searchPath = await environment.current()[ShellVariable.path.rawValue] ?? ""
        }
    }
}
