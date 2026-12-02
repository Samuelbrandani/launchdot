import SwiftUI
import LaunchdotCore

struct CreateDeviceSheet: View {
    @State private var model: CreateDeviceModel
    @Environment(\.dismiss) private var dismiss
    private let onCreated: () -> Void

    init(toolbox: DeviceToolbox, onCreated: @escaping () -> Void) {
        _model = State(initialValue: CreateDeviceModel(toolbox: toolbox))
        self.onCreated = onCreated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New device")
                .font(.headline)
            Picker("Type", selection: $model.platform) {
                ForEach(CreateDeviceModel.Platform.allCases) { platform in
                    Text(platform.rawValue).tag(platform)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField("Name", text: $model.name)
                .textFieldStyle(.roundedBorder)
            switch model.platform {
            case .iosSimulator:
                simulatorPickers
            case .androidEmulator:
                emulatorPickers
            }
            if let message = model.emptyStateMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                if model.isLoading || model.isCreating {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create") {
                    Task {
                        if await model.create() {
                            onCreated()
                            dismiss()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canCreate)
            }
        }
        .padding(16)
        .frame(width: 400)
        .task { await model.load() }
    }

    private var simulatorPickers: some View {
        Group {
            Picker("Runtime", selection: Binding(get: { model.selectedRuntimeID }, set: { model.selectRuntime($0) })) {
                ForEach(model.runtimes) { runtime in
                    Text(runtime.name).tag(Optional(runtime.identifier))
                }
            }
            Picker("Device type", selection: Binding(get: { model.selectedDeviceTypeID }, set: { model.selectDeviceType($0) })) {
                ForEach(model.deviceTypes) { type in
                    Text(type.name).tag(Optional(type.identifier))
                }
            }
        }
    }

    private var emulatorPickers: some View {
        Group {
            Picker("System image", selection: $model.selectedSystemImageID) {
                ForEach(model.systemImages) { image in
                    Text(image.description).tag(Optional(image.packageID))
                }
            }
            Picker("Device profile", selection: $model.selectedProfile) {
                ForEach(model.deviceProfiles, id: \.self) { profile in
                    Text(profile).tag(Optional(profile))
                }
            }
        }
    }
}
