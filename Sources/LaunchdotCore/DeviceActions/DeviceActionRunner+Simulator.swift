import Foundation

extension DeviceActionRunner {
    func performOnSimulator(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        let udid = device.id
        switch action {
        case .boot:
            try await simctl.boot(udid: udid)
            try? await simctl.openSimulatorApp(udid: udid)
        case .shutdown:
            await finishActiveRecording(on: device)
            try await simctl.shutdown(udid: udid)
        case .wipe:
            await finishActiveRecording(on: device)
            try await simctl.shutdown(udid: udid)
            try await simctl.erase(udid: udid)
        case .delete:
            await finishActiveRecording(on: device)
            try await simctl.shutdown(udid: udid)
            try await simctl.delete(udid: udid)
        case .screenshot:
            let file = try outputFile(.screenshot, for: device)
            try await simctl.screenshot(udid: udid, to: file)
            return .file(file)
        case .startRecording:
            try await beginRecording(on: device) { file in
                ActiveRecording(command: try simctl.startRecording(udid: udid, to: file), localFile: file, remoteFile: nil)
            }
        case .stopRecording:
            return .file(try await finishRecording(on: device))
        case .openDeepLink(let url):
            try await simctl.openURL(udid: udid, url: url)
        case .setLocation(let latitude, let longitude):
            try await simctl.setLocation(udid: udid, latitude: latitude, longitude: longitude)
        case .setAppearance(let dark):
            try await simctl.setAppearance(udid: udid, dark: dark)
        case .install(let url):
            try await simctl.install(udid: udid, appPath: url.path)
        case .coldBoot, .setNetwork:
            throw unsupported(action, device)
        }
        return .done
    }
}

extension DeviceActionRunner {
    func performOnAndroid(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        throw unsupported(action, device)
    }

    func performOnPhysicalIOS(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        throw unsupported(action, device)
    }
}
