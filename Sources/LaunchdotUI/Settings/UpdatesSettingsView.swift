import LaunchdotCore
import SwiftUI

extension UpdateChannel {
    var title: String {
        switch self {
        case .stable: "Stable"
        case .beta: "Beta"
        }
    }

    var explanation: String {
        switch self {
        case .stable: "Tested releases only."
        case .beta: "Early builds. Beta releases may be rough; stable releases are still offered."
        }
    }
}

struct UpdatesSettingsView: View {
    @StateObject private var channel: PreferenceField<UpdateChannel>
    private let updates: (any UpdateControlling)?

    init(dependencies: SettingsDependencies) {
        _channel = StateObject(wrappedValue: PreferenceField(
            preferences: dependencies.model.preferences,
            key: UpdatePreferences.channel
        ))
        updates = dependencies.updates
    }

    var body: some View {
        Form {
            if let updates {
                UpdateCheckSection(controller: updates)
            }
            Section("Update channel") {
                Picker("Receive", selection: $channel.value) {
                    ForEach(UpdateChannel.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.radioGroup)
                Text(channel.value.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct UpdateCheckSection: View {
    let controller: any UpdateControlling
    @State private var automaticChecks: Bool

    init(controller: any UpdateControlling) {
        self.controller = controller
        _automaticChecks = State(initialValue: controller.automaticallyChecksForUpdates)
    }

    var body: some View {
        Section("Updates") {
            Toggle("Check for updates automatically", isOn: automaticChecksBinding)
            Button("Check for Updates…") {
                controller.checkForUpdates()
            }
            .disabled(!controller.canCheckForUpdates)
        }
    }

    private var automaticChecksBinding: Binding<Bool> {
        Binding(
            get: { automaticChecks },
            set: { newValue in
                automaticChecks = newValue
                controller.automaticallyChecksForUpdates = newValue
            }
        )
    }
}
