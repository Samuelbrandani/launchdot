import LaunchdotCore
import SwiftUI

@MainActor
final class ShortcutsSettingsModel: ObservableObject {
    @Published private(set) var bindings: [ShortcutAction: Shortcut]
    let hotkeys: HotkeyManager
    private let preferences: PreferencesStore

    init(preferences: PreferencesStore, hotkeys: HotkeyManager) {
        self.preferences = preferences
        self.hotkeys = hotkeys
        bindings = preferences.value(for: ShortcutPreferences.bindings)
    }

    func set(_ shortcut: Shortcut?, for action: ShortcutAction) {
        var next = bindings
        next[action] = shortcut
        commit(next)
    }

    func resetToDefaults() {
        commit(ShortcutPreferences.bindings.defaultValue)
    }

    private func commit(_ next: [ShortcutAction: Shortcut]) {
        bindings = next
        preferences.set(next, for: ShortcutPreferences.bindings)
        hotkeys.apply(next)
    }
}

struct ShortcutsSettingsView: View {
    @StateObject private var model: ShortcutsSettingsModel

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: ShortcutsSettingsModel(
            preferences: dependencies.model.preferences,
            hotkeys: dependencies.hotkeys
        ))
    }

    var body: some View {
        Form {
            Section("Global shortcuts") {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(action.title)
                            Spacer()
                            ShortcutRecorderView(shortcut: model.bindings[action]) { model.set($0, for: action) }
                                .frame(width: 150, height: 24)
                            Button("Clear") { model.set(nil, for: action) }
                                .disabled(model.bindings[action] == nil)
                        }
                        if let issue = model.hotkeys.issues[action] {
                            Text(issue.message)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            Section {
                Button("Restore Defaults") { model.resetToDefaults() }
                Text("Click a field and press the combination. Delete clears it, Escape cancels. A shortcut needs ⌘, ⌥ or ⌃.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
