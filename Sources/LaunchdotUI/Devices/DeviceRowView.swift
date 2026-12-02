import SwiftUI
import LaunchdotCore

struct DeviceAppInfo: Equatable {
    let projectName: String
    let targetName: String
    let status: RunStatus

    var isLive: Bool {
        status.isLive
    }

    var statusLabel: String {
        switch status {
        case .starting, .building: "building"
        case .running: "running"
        case .reloading: "reloading"
        case .stopped: "stopped"
        case .failed: "failed"
        }
    }
}

enum DeviceRowText {
    static func subtitle(for device: Device, app: DeviceAppInfo? = nil) -> String {
        if let app {
            return "\(app.projectName) · \(app.targetName) · \(app.statusLabel)"
        }
        return "\(kind(of: device)) · \(state(of: device.state))"
    }

    private static func kind(of device: Device) -> String {
        switch (device.platform, device.kind) {
        case (.ios, .simulator): "iOS Simulator"
        case (.ios, _): "iPhone or iPad"
        case (.android, .emulator): "Android Emulator"
        case (.android, _): "Android device"
        default: "Device"
        }
    }

    private static func state(of state: DeviceState) -> String {
        switch state {
        case .booted: "Booted"
        case .offline: "Offline"
        case .available: "Stopped"
        }
    }
}

extension DeviceMenuItem {
    var immediateAction: DeviceAction? {
        switch self {
        case .boot: .boot
        case .shutdown: .shutdown
        case .coldBoot: .coldBoot
        case .wipe: .wipe
        case .delete: .delete
        case .screenshot: .screenshot
        case .startRecording: .startRecording
        case .stopRecording: .stopRecording
        case .lightMode: .setAppearance(dark: false)
        case .darkMode: .setAppearance(dark: true)
        case .networkOn: .setNetwork(enabled: true)
        case .networkOff: .setNetwork(enabled: false)
        case .openDeepLink, .setLocation, .install, .copyID, .copyName: nil
        }
    }
}

struct DeviceRowView: View {
    let device: Device
    let panel: DevicesPanelModel
    let model: AppModel
    let onChoose: (DeviceMenuItem) -> Void

    var body: some View {
        let isRecording = panel.recordingDeviceIDs.contains(device.id)
        let items = DeviceMenuItem.allCases.filter { $0.isAvailable(on: device, isRecording: isRecording) }
        let liveSession = model.sessions.sessions.first { $0.device.id == device.id && $0.status.isLive }
        let app = liveSession.map { DeviceAppInfo(projectName: $0.project.name, targetName: $0.target.name, status: $0.status) }
        HStack(spacing: 8) {
            if let liveSession, let app {
                MoonGlyphView(
                    phase: MoonPhase.aggregate(samples: [MoonPhaseSample(status: liveSession.status, progress: liveSession.buildProgress)]),
                    label: app.statusLabel
                )
            } else {
                Circle()
                    .fill(stateColor)
                    .frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .lineLimit(1)
                Text(DeviceRowText.subtitle(for: device, app: app))
                    .font(.caption)
                    .foregroundStyle(app == nil ? Palette.muted.color : Palette.wax.color)
            }
            Spacer(minLength: 8)
            if device.state == .booted, let avdName = panel.avdName(for: device) {
                EmulatorMemoryLabel(model: model, avdName: avdName)
            }
            if isRecording {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(.red)
            }
            if panel.busyDeviceIDs.contains(device.id) {
                ProgressView()
                    .controlSize(.small)
            }
            Menu {
                ForEach(items, id: \.self) { item in
                    Button(item.title, role: item.isDestructive ? .destructive : nil) {
                        onChoose(item)
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    private var stateColor: Color {
        switch device.state {
        case .booted: .green
        case .offline: .orange
        case .available: .secondary
        }
    }
}
