import Foundation
import Observation
import LaunchdotCore

public enum DeviceFeedback: Equatable, Sendable {
    case done(String)
    case saved(URL)
    case failed(String)
}

public enum InstallState: Equatable, Sendable {
    case idle
    case installing(deviceID: String)
    case failed(String)
}

public struct ActionConfirmation: Equatable, Sendable {
    public let title: String
    public let message: String
    public let confirmLabel: String
    public let isDestructive: Bool
}

@MainActor
@Observable
public final class DevicesPanelModel {
    public private(set) var devices: [Device] = []
    public private(set) var isRefreshing = false
    public private(set) var recordingDeviceIDs: Set<String> = []
    public private(set) var busyDeviceIDs: Set<String> = []
    public private(set) var feedback: DeviceFeedback?
    public private(set) var installState: InstallState = .idle
    public private(set) var outputDirectory: URL
    public private(set) var bundletoolAvailable = false
    public var pendingInstall: AppArtifact?

    public private(set) var runningAvdNames: [String: String] = [:]

    @ObservationIgnored public var projectID: @MainActor () -> String? = { nil }
    public private(set) var toolbox: DeviceToolbox
    private let flutterDevices: @MainActor () -> [Device]
    private let preferences: PreferencesStore
    private let history: DeviceHistoryStore
    private let clipboard: any ClipboardWriting

    public init(
        flutterDevices: @escaping @MainActor () -> [Device],
        toolbox: DeviceToolbox,
        preferences: PreferencesStore,
        history: DeviceHistoryStore,
        clipboard: any ClipboardWriting
    ) {
        self.flutterDevices = flutterDevices
        self.toolbox = toolbox
        self.preferences = preferences
        self.history = history
        self.clipboard = clipboard
        outputDirectory = preferences.value(for: DevicePreferences.outputDirectory)
    }

    public var flutterDeviceIDs: [String] {
        flutterDevices().map(\.id)
    }

    public var currentHistory: ProjectActionHistory {
        history.history(for: projectID())
    }

    public var eligibleInstallDevices: [Device] {
        pendingInstall?.eligibleDevices(among: devices, bundletoolAvailable: bundletoolAvailable) ?? []
    }

    public var isInstalling: Bool {
        if case .installing = installState { return true }
        return false
    }

    public func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        devices = DeviceInventory.merge(flutterDevices: flutterDevices(), snapshot: snapshot)
        runningAvdNames = snapshot.runningAvdNames
        bundletoolAvailable = toolbox.isBundletoolAvailable
    }

    public func replaceToolbox(_ newToolbox: DeviceToolbox) {
        toolbox = newToolbox
        recordingDeviceIDs = []
        bundletoolAvailable = newToolbox.isBundletoolAvailable
    }

    public func avdName(for device: Device) -> String? {
        guard device.platform == .android, device.kind == .emulator else { return nil }
        if device.state == .available {
            return device.id
        }
        return runningAvdNames[device.id]
    }

    public func launchesAndroidEmulator(_ action: DeviceAction, on device: Device) -> Bool {
        guard action == .boot || action == .coldBoot else { return false }
        return device.platform == .android && device.kind == .emulator && device.state != .booted
    }

    public func perform(_ action: DeviceAction, on device: Device) async {
        guard !busyDeviceIDs.contains(device.id) else { return }
        busyDeviceIDs.insert(device.id)
        defer { busyDeviceIDs.remove(device.id) }
        let toolbox = toolbox
        do {
            let result = try await toolbox.actionRunner(outputDirectory: outputDirectory).perform(action, on: device)
            await syncRecordingState(of: device, in: toolbox)
            recordSuccess(of: action, on: device)
            switch result {
            case .file(let url):
                clipboard.copyFile(url)
                feedback = .saved(url)
            case .done:
                feedback = .done(Self.successText(for: action, on: device))
            }
            if Self.changesDeviceList(action) {
                await refresh()
            }
        } catch {
            await syncRecordingState(of: device, in: toolbox)
            feedback = .failed(error.localizedDescription)
        }
    }

    public func confirmation(for action: DeviceAction, on device: Device) -> ActionConfirmation? {
        switch action {
        case .wipe:
            return ActionConfirmation(
                title: "Wipe \(device.name)?",
                message: "All apps and data on this device will be erased.",
                confirmLabel: "Wipe",
                isDestructive: true
            )
        case .delete:
            return ActionConfirmation(
                title: "Delete \(device.name)?",
                message: "The device and its data will be removed permanently.",
                confirmLabel: "Delete",
                isDestructive: true
            )
        default:
            return nil
        }
    }

    public func copyID(_ device: Device) {
        clipboard.copyText(device.id)
    }

    public func copyName(_ device: Device) {
        clipboard.copyText(device.name)
    }

    public func setOutputDirectory(_ url: URL) {
        outputDirectory = url
        preferences.set(url, for: DevicePreferences.outputDirectory)
    }

    public func dismissFeedback() {
        feedback = nil
    }

    public func receiveDrop(_ urls: [URL]) -> Bool {
        guard !isInstalling, let artifact = urls.lazy.compactMap({ AppArtifact(url: $0) }).first else { return false }
        pendingInstall = artifact
        installState = .idle
        return true
    }

    public func cancelInstall() {
        pendingInstall = nil
        installState = .idle
    }

    public func installPending(on device: Device, launchAfter: Bool) async {
        guard let artifact = pendingInstall, !isInstalling else { return }
        installState = .installing(deviceID: device.id)
        let coordinator = InstallCoordinator(runner: toolbox.actionRunner(outputDirectory: outputDirectory))
        do {
            let outcome = try await coordinator.install(artifact, on: device, launchAfter: launchAfter)
            pendingInstall = nil
            installState = .idle
            feedback = .done(Self.text(for: outcome, artifact: artifact, device: device))
        } catch {
            installState = .failed(error.localizedDescription)
        }
    }

    private func recordSuccess(of action: DeviceAction, on device: Device) {
        switch action {
        case .openDeepLink(let url):
            history.recordDeepLink(url, projectID: projectID())
        case .setLocation(let latitude, let longitude):
            history.recordLocation(SavedLocation(latitude: latitude, longitude: longitude), projectID: projectID())
        default:
            break
        }
    }

    private func syncRecordingState(of device: Device, in actionToolbox: DeviceToolbox) async {
        let recording = await actionToolbox.recordings.isRecording(device.id)
        guard actionToolbox.recordings === toolbox.recordings else { return }
        if recording {
            recordingDeviceIDs.insert(device.id)
        } else {
            recordingDeviceIDs.remove(device.id)
        }
    }

    private static func changesDeviceList(_ action: DeviceAction) -> Bool {
        switch action {
        case .boot, .shutdown, .coldBoot, .wipe, .delete: true
        default: false
        }
    }

    private static func successText(for action: DeviceAction, on device: Device) -> String {
        switch action {
        case .boot: "Booting \(device.name)"
        case .shutdown: "Shut down \(device.name)"
        case .coldBoot: "Cold booting \(device.name)"
        case .wipe: "Wiped \(device.name)"
        case .delete: "Deleted \(device.name)"
        case .startRecording: "Recording \(device.name)"
        case .openDeepLink: "Opened link on \(device.name)"
        case .setLocation: "Location set on \(device.name)"
        case .setAppearance(let dark): "\(dark ? "Dark" : "Light") mode on \(device.name)"
        case .setNetwork(let enabled): "Network \(enabled ? "on" : "off") on \(device.name)"
        case .install: "Installed on \(device.name)"
        case .screenshot, .stopRecording: "Saved"
        }
    }

    private static func text(for outcome: InstallOutcome, artifact: AppArtifact, device: Device) -> String {
        switch outcome {
        case .installed: "Installed \(artifact.displayName) on \(device.name)"
        case .launched: "Installed and launched \(artifact.displayName) on \(device.name)"
        case .installedLaunchFailed(let reason): "Installed \(artifact.displayName) on \(device.name), but it did not launch: \(reason)"
        }
    }
}
