import Foundation

extension DeviceActionRunner {
    static let emulatorShutdownTimeout: Duration = .seconds(20)
    static let emulatorPollInterval: Duration = .milliseconds(500)

    func performOnAndroid(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        let serial = device.id
        switch action {
        case .boot:
            guard !device.hasEmulatorSerial else {
                throw DeviceActionError.invalidState("\(device.name) is already running.")
            }
            try await avd.launch(name: device.id, coldBoot: false, wipeData: false)
        case .shutdown:
            guard device.hasEmulatorSerial else {
                throw DeviceActionError.invalidState("\(device.name) is not running.")
            }
            await finishActiveRecording(on: device)
            try await adb.killEmulator(serial: serial)
        case .coldBoot:
            try await relaunchEmulator(device, coldBoot: true, wipeData: false)
        case .wipe:
            try await relaunchEmulator(device, coldBoot: false, wipeData: true)
        case .delete:
            let name = try await stopEmulatorIfRunning(device)
            try await avd.delete(name: name)
        case .screenshot:
            let file = try outputFile(.screenshot, for: device)
            try await adb.screenshot(serial: serial, to: file)
            return .file(file)
        case .startRecording:
            try await beginRecording(on: device) { file in
                let remoteFile = "/sdcard/\(file.deletingPathExtension().lastPathComponent).mp4"
                return ActiveRecording(
                    command: try adb.startScreenRecording(serial: serial, remotePath: remoteFile),
                    localFile: file,
                    remoteFile: remoteFile
                )
            }
        case .stopRecording:
            return .file(try await finishRecording(on: device))
        case .openDeepLink(let url):
            try await adb.openURL(serial: serial, url: url)
        case .setLocation(let latitude, let longitude):
            try await adb.setLocation(serial: serial, latitude: latitude, longitude: longitude)
        case .setAppearance(let dark):
            try await adb.setNightMode(serial: serial, dark: dark)
        case .setNetwork(let enabled):
            try await adb.setNetwork(serial: serial, enabled: enabled)
        case .install(let url):
            try await installOnAndroid(url, serial: serial)
        }
        return .done
    }

    private func installOnAndroid(_ url: URL, serial: String) async throws {
        guard let artifact = AppArtifact(url: url) else {
            throw DeviceActionError.unsupportedArtifact(url.lastPathComponent)
        }
        switch artifact.kind {
        case .apk:
            try await adb.install(serial: serial, apkPath: url.path)
        case .aab:
            try await bundletool.install(bundle: url, serial: serial)
        case .app, .ipa:
            throw DeviceActionError.unsupportedArtifact(url.lastPathComponent)
        }
    }

    private func relaunchEmulator(_ device: Device, coldBoot: Bool, wipeData: Bool) async throws {
        let name = try await stopEmulatorIfRunning(device)
        try await avd.launch(name: name, coldBoot: coldBoot, wipeData: wipeData)
    }

    private func stopEmulatorIfRunning(_ device: Device) async throws -> String {
        guard device.hasEmulatorSerial else { return device.id }
        guard let name = try await adb.avdName(serial: device.id) else {
            throw DeviceActionError.malformedOutput("adb emu avd name")
        }
        await finishActiveRecording(on: device)
        try await adb.killEmulator(serial: device.id)
        try await waitUntilGone(serial: device.id)
        return name
    }

    private func waitUntilGone(serial: String) async throws {
        let deadline = ContinuousClock.now + Self.emulatorShutdownTimeout
        while try await adb.devices().contains(where: { $0.serial == serial }) {
            if ContinuousClock.now >= deadline {
                throw DeviceActionError.invalidState("Emulator \(serial) did not shut down in time.")
            }
            try await Task.sleep(for: Self.emulatorPollInterval)
        }
    }
}
