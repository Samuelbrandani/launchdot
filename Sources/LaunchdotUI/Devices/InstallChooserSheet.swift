import SwiftUI
import LaunchdotCore

struct InstallChooserSheet: View {
    let panel: DevicesPanelModel
    let artifact: AppArtifact
    @State private var launchAfterInstall = true

    var body: some View {
        let devices = panel.eligibleInstallDevices
        VStack(alignment: .leading, spacing: 12) {
            Text("Install \(artifact.displayName)")
                .font(.headline)
            if devices.isEmpty {
                Text(emptyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(devices) { device in
                    Button {
                        Task { await panel.installPending(on: device, launchAfter: launchAfterInstall) }
                    } label: {
                        HStack {
                            Text(device.name)
                            Spacer()
                            Text(DeviceRowText.subtitle(for: device))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(panel.isInstalling)
                }
            }
            Toggle("Launch after install", isOn: $launchAfterInstall)
            if case .failed(let message) = panel.installState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                if panel.isInstalling {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel") { panel.cancelInstall() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 380)
        .task { await panel.refresh() }
    }

    private var emptyMessage: String {
        if artifact.kind == .aab && !panel.bundletoolAvailable {
            return "Installing an .aab needs bundletool. Install it with: brew install bundletool"
        }
        return "No booted device can run this build. Boot one from the Devices section."
    }
}
