import SwiftUI

public struct DisplaySettingsView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    private var modeBinding: Binding<DisplayPlacementMode> {
        Binding(
            get: { model.placement.mode },
            set: { model.setPlacementMode($0) }
        )
    }

    private var specificBinding: Binding<String> {
        Binding(
            get: { model.placement.specificUUID ?? "" },
            set: { model.setPlacement(.specific(displayUUID: $0)) }
        )
    }

    private var choices: [DisplayChoice] {
        DisplayChoices.make(screens: model.screens, placement: model.placement, knownNames: model.knownDisplayNames)
    }

    public var body: some View {
        Form {
            Picker("Show the dot on", selection: modeBinding) {
                ForEach(DisplayPlacementMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if model.placement.mode == .specific {
                Picker("Display", selection: specificBinding) {
                    ForEach(choices) { choice in
                        Text(choice.label).tag(choice.id)
                    }
                }
            }
            Button("Identify displays") { model.identifyDisplays() }
            if let message = model.displayStatusMessage {
                Text(message).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
