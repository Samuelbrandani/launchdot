import SwiftUI
import AppKit
import LaunchdotCore

enum DevicePrompt: Identifiable {
    case deepLink(Device)
    case location(Device)

    var id: String {
        switch self {
        case .deepLink(let device): "link-\(device.id)"
        case .location(let device): "location-\(device.id)"
        }
    }
}

struct PendingConfirmation: Identifiable {
    let id = UUID()
    let action: DeviceAction
    let device: Device
    let confirmation: ActionConfirmation
}

struct PendingEmulatorLaunch {
    let action: DeviceAction
    let device: Device
}

public struct DevicesSectionView: View {
    private let model: AppModel
    @State private var isCreating = false
    @State private var prompt: DevicePrompt?
    @State private var pendingConfirmation: PendingConfirmation?
    @State private var pendingEmulatorLaunch: PendingEmulatorLaunch?

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        let panel = model.devicePanel
        let launch = pendingEmulatorLaunch
        VStack(alignment: .leading, spacing: 8) {
            header(panel)
            if panel.devices.isEmpty {
                Text(panel.isRefreshing ? "Looking for devices…" : "No simulators, emulators or devices found.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(panel.devices) { device in
                        DeviceRowView(device: device, panel: panel, model: model) { item in
                            choose(item, on: device, panel: panel)
                        }
                    }
                }
                .emulatorLaunchConfirmation(
                    isPresented: Binding(
                        get: { pendingEmulatorLaunch != nil },
                        set: { if !$0 { pendingEmulatorLaunch = nil } }
                    ),
                    onConfirm: {
                        if let launch {
                            run(launch.action, on: launch.device, panel: panel)
                        }
                    }
                )
            }
            if let feedback = panel.feedback {
                FeedbackLine(feedback: feedback, dismiss: panel.dismissFeedback)
            }
        }
        .task { await panel.refresh() }
        .onChange(of: panel.flutterDeviceIDs) { _, _ in
            Task { await panel.refresh() }
        }
        .onChange(of: model.presentation) { _, presentation in
            if presentation == .panel {
                Task { await panel.refresh() }
            }
        }
        .sheet(isPresented: $isCreating) {
            CreateDeviceSheet(toolbox: panel.toolbox) {
                Task { await panel.refresh() }
            }
        }
        .sheet(item: $prompt) { current in
            promptSheet(current, panel: panel)
        }
        .sheet(item: Bindable(panel).pendingInstall) { artifact in
            InstallChooserSheet(panel: panel, artifact: artifact)
        }
        .confirmationDialog(
            pendingConfirmation?.confirmation.title ?? "",
            isPresented: Binding(
                get: { pendingConfirmation != nil },
                set: { if !$0 { pendingConfirmation = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingConfirmation
        ) { pending in
            Button(pending.confirmation.confirmLabel, role: pending.confirmation.isDestructive ? .destructive : nil) {
                launchOrConfirm(pending.action, on: pending.device, panel: panel)
            }
        } message: { pending in
            Text(pending.confirmation.message)
        }
    }

    private func header(_ panel: DevicesPanelModel) -> some View {
        HStack(spacing: 8) {
            Text("Devices")
                .font(.headline)
            Spacer()
            if panel.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }
            Button {
                Task { await panel.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh")
            Button {
                isCreating = true
            } label: {
                Image(systemName: "plus")
            }
            .help("Create a simulator or emulator")
            Menu {
                Text("Saved to \(panel.outputDirectory.lastPathComponent)")
                Button("Choose Folder…") {
                    if let folder = OpenPanels.chooseFolder(startingAt: panel.outputDirectory) {
                        panel.setOutputDirectory(folder)
                    }
                }
            } label: {
                Image(systemName: "folder")
            }
            .menuIndicator(.hidden)
            .help("Screenshots and recordings folder")
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func promptSheet(_ current: DevicePrompt, panel: DevicesPanelModel) -> some View {
        switch current {
        case .deepLink(let device):
            DeepLinkSheet(
                device: device,
                history: panel.currentHistory.deepLinks,
                onOpen: { url in
                    prompt = nil
                    run(.openDeepLink(url), on: device, panel: panel)
                },
                onCancel: { prompt = nil }
            )
        case .location(let device):
            LocationSheet(
                device: device,
                history: panel.currentHistory.locations,
                onSet: { location in
                    prompt = nil
                    run(.setLocation(latitude: location.latitude, longitude: location.longitude), on: device, panel: panel)
                },
                onCancel: { prompt = nil }
            )
        }
    }

    private func choose(_ item: DeviceMenuItem, on device: Device, panel: DevicesPanelModel) {
        switch item {
        case .openDeepLink:
            prompt = .deepLink(device)
        case .setLocation:
            prompt = .location(device)
        case .install:
            if let build = OpenPanels.chooseBuild() {
                _ = panel.receiveDrop([build])
            }
        case .copyID:
            panel.copyID(device)
        case .copyName:
            panel.copyName(device)
        default:
            if let action = item.immediateAction {
                request(action, on: device, panel: panel)
            }
        }
    }

    private func request(_ action: DeviceAction, on device: Device, panel: DevicesPanelModel) {
        if let confirmation = panel.confirmation(for: action, on: device) {
            pendingConfirmation = PendingConfirmation(action: action, device: device, confirmation: confirmation)
        } else {
            launchOrConfirm(action, on: device, panel: panel)
        }
    }

    private func launchOrConfirm(_ action: DeviceAction, on device: Device, panel: DevicesPanelModel) {
        guard panel.launchesAndroidEmulator(action, on: device) else {
            run(action, on: device, panel: panel)
            return
        }
        let processes = model.processes
        Task {
            if await processes.shouldConfirmEmulatorLaunch() {
                pendingEmulatorLaunch = PendingEmulatorLaunch(action: action, device: device)
            } else {
                run(action, on: device, panel: panel)
            }
        }
    }

    private func run(_ action: DeviceAction, on device: Device, panel: DevicesPanelModel) {
        Task { await panel.perform(action, on: device) }
    }
}

struct FeedbackLine: View {
    let feedback: DeviceFeedback
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(message)
                .font(.caption)
                .foregroundStyle(isFailure ? Color.red : Color.secondary)
                .lineLimit(2)
            Spacer()
            if case .saved(let url) = feedback {
                Button("Reveal") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.link)
                .font(.caption)
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
        }
    }

    private var message: String {
        switch feedback {
        case .done(let text): text
        case .saved(let url): "Saved \(url.lastPathComponent), copied to the clipboard"
        case .failed(let text): text
        }
    }

    private var isFailure: Bool {
        if case .failed = feedback { return true }
        return false
    }
}
