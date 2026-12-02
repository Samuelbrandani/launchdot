import LaunchdotCore
import SwiftUI

extension NotificationKind {
    var title: String {
        switch self {
        case .buildFinished: "Build finished (panel closed)"
        case .buildFailed: "Build failed"
        case .sessionExited: "Session exited unexpectedly"
        case .deviceDisconnected: "Device disconnected during a session"
        }
    }
}

struct NotificationsSettingsView: View {
    @StateObject private var enabled: PreferenceField<Set<NotificationKind>>

    init(dependencies: SettingsDependencies) {
        _enabled = StateObject(wrappedValue: PreferenceField(
            preferences: dependencies.model.preferences,
            key: SessionPreferences.enabledNotifications
        ))
    }

    var body: some View {
        Form {
            Section("Notify me when") {
                ForEach(NotificationKind.allCases, id: \.self) { kind in
                    Toggle(kind.title, isOn: binding(for: kind))
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for kind: NotificationKind) -> Binding<Bool> {
        Binding(
            get: { enabled.value.contains(kind) },
            set: { isOn in
                if isOn {
                    enabled.value.insert(kind)
                } else {
                    enabled.value.remove(kind)
                }
            }
        )
    }
}
