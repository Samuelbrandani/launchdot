import Foundation

extension DeviceActionRunner {
    func performOnPhysicalIOS(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        switch action {
        case .install(let url):
            try await devicectl.install(deviceID: device.id, path: url.path)
            return .done
        default:
            throw unsupported(action, device)
        }
    }

    public func launchInstalled(_ artifact: AppArtifact, on device: Device) async throws {
        let identifier = try await inspector.identifier(of: artifact)
        switch DeviceCategory(device) {
        case .simulator:
            try await simctl.launch(udid: device.id, bundleIdentifier: identifier)
        case .physicalIOS:
            try await devicectl.launch(deviceID: device.id, bundleIdentifier: identifier)
        case .emulator, .physicalAndroid:
            try await adb.launch(serial: device.id, package: identifier)
        case .unsupported:
            throw DeviceActionError.unsupported(action: "launch", device: device.name)
        }
    }
}
