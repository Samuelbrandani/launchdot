import Foundation
import Observation
import LaunchdotCore

@MainActor
@Observable
public final class CreateDeviceModel {
    public enum Platform: String, CaseIterable, Identifiable, Sendable {
        case iosSimulator = "iOS Simulator"
        case androidEmulator = "Android Emulator"

        public var id: String { rawValue }
    }

    public var platform: Platform = .iosSimulator
    public var name = ""
    public var selectedSystemImageID: String?
    public var selectedProfile: String?
    public private(set) var runtimes: [SimulatorRuntime] = []
    public private(set) var systemImages: [SystemImage] = []
    public private(set) var deviceProfiles: [String] = []
    public private(set) var selectedRuntimeID: String?
    public private(set) var selectedDeviceTypeID: String?
    public private(set) var isLoading = false
    public private(set) var isCreating = false
    public private(set) var errorMessage: String?

    private let toolbox: DeviceToolbox

    public init(toolbox: DeviceToolbox) {
        self.toolbox = toolbox
    }

    public var deviceTypes: [SimulatorDeviceType] {
        runtimes.first { $0.identifier == selectedRuntimeID }?.supportedDeviceTypes ?? []
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var canCreate: Bool {
        guard !trimmedName.isEmpty, !isCreating else { return false }
        switch platform {
        case .iosSimulator: return selectedRuntimeID != nil && selectedDeviceTypeID != nil
        case .androidEmulator: return selectedSystemImageID != nil && selectedProfile != nil
        }
    }

    public var emptyStateMessage: String? {
        switch platform {
        case .iosSimulator:
            return runtimes.isEmpty ? "No iOS runtimes found. Install one in Xcode under Settings > Components." : nil
        case .androidEmulator:
            return systemImages.isEmpty ? "No Android system images installed. Install one with sdkmanager." : nil
        }
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        async let loadedRuntimes = try? await toolbox.simctl.runtimes()
        async let loadedImages = try? await toolbox.avd.systemImages()
        async let loadedProfiles = try? await toolbox.avd.deviceProfiles()
        let (runtimeList, imageList, profileList) = await (loadedRuntimes, loadedImages, loadedProfiles)
        runtimes = runtimeList ?? []
        systemImages = imageList ?? []
        deviceProfiles = profileList ?? []
        selectedRuntimeID = nil
        selectedDeviceTypeID = nil
        selectRuntime(runtimes.first?.identifier)
        selectedSystemImageID = systemImages.first?.packageID
        selectedProfile = deviceProfiles.first { $0.hasPrefix("pixel") } ?? deviceProfiles.first
    }

    public func selectRuntime(_ identifier: String?) {
        selectedRuntimeID = identifier
        let available = deviceTypes
        if let current = selectedDeviceTypeID, available.contains(where: { $0.identifier == current }) { return }
        selectedDeviceTypeID = available.first?.identifier
    }

    public func selectDeviceType(_ identifier: String?) {
        selectedDeviceTypeID = identifier
    }

    public func create() async -> Bool {
        guard canCreate else { return false }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            switch platform {
            case .iosSimulator:
                guard let deviceType = selectedDeviceTypeID, let runtime = selectedRuntimeID else { return false }
                _ = try await toolbox.simctl.create(name: trimmedName, deviceTypeIdentifier: deviceType, runtimeIdentifier: runtime)
            case .androidEmulator:
                guard let image = selectedSystemImageID, let profile = selectedProfile else { return false }
                try await toolbox.avd.create(name: trimmedName, systemImagePackage: image, deviceProfile: profile)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
