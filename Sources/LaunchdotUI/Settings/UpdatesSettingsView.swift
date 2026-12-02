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
        case .beta: "Early builds with new features. May be less stable."
        }
    }
}

struct UpdatesSettingsView: View {
    @StateObject private var channel: PreferenceField<UpdateChannel>

    init(dependencies: SettingsDependencies) {
        _channel = StateObject(wrappedValue: PreferenceField(
            preferences: dependencies.model.preferences,
            key: UpdatePreferences.channel
        ))
    }

    var body: some View {
        Form {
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
