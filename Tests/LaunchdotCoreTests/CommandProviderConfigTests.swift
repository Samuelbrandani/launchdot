import XCTest
@testable import LaunchdotCore

final class CommandProviderConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> CommandProviderConfig {
        try JSONDecoder().decode(CommandProviderConfig.self, from: Data(json.utf8))
    }

    func testDecodesFullBlockFromSpec() throws {
        let config = try decode("""
        {
          "provider": "command",
          "cwd": ".",
          "devices": "xcrun simctl list devices booted -j",
          "devicesFormat": "simctl-json",
          "run": "npx expo run:ios --device {device}",
          "keys": { "reload": "r", "restart": "R", "stop": "^C" },
          "ready": "Logs for your project will appear below"
        }
        """)
        XCTAssertNil(config.preset)
        XCTAssertEqual(config.devicesFormat, .simctlJSON)
        XCTAssertEqual(config.keys, CommandKeys(reload: "r", restart: "R", stop: "^C"))
        XCTAssertEqual(config.run, "npx expo run:ios --device {device}")
    }

    func testDecodesPresetOnly() throws {
        XCTAssertEqual(try decode(#"{"preset":"react-native"}"#).preset, .reactNative)
    }

    func testRejectsUnknownFormat() {
        XCTAssertThrowsError(try decode(#"{"devicesFormat":"xml"}"#))
    }

    func testExplicitConfigResolves() throws {
        let resolved = try CommandProviderConfig(
            devices: "xcrun simctl list devices booted -j",
            devicesFormat: .simctlJSON,
            run: "npx expo run:ios --device {device}",
            keys: CommandKeys(reload: "r", restart: "R", stop: "^C"),
            ready: "Logs for your project will appear below"
        ).resolved()
        XCTAssertEqual(resolved.deviceSources, [DeviceSource(command: "xcrun simctl list devices booted -j", format: .simctlJSON, platform: .ios)])
        XCTAssertEqual(resolved.run.command(for: .ios), "npx expo run:ios --device {device}")
        XCTAssertEqual(resolved.run.command(for: .android), "npx expo run:ios --device {device}")
        XCTAssertEqual(resolved.keys.reload?.bytes, [0x72])
        XCTAssertEqual(resolved.keys.restart?.bytes, [0x52])
        XCTAssertEqual(resolved.keys.stop.bytes, [0x03])
        XCTAssertEqual(resolved.readyPattern, "Logs for your project will appear below")
    }

    func testMissingRunWithoutPresetThrows() {
        XCTAssertThrowsError(try CommandProviderConfig().resolved()) { error in
            XCTAssertEqual(error as? CommandConfigError, .missingRunCommand)
        }
    }

    func testInvalidReadyPatternThrows() {
        XCTAssertThrowsError(try CommandProviderConfig(run: "x", ready: "([").resolved()) { error in
            XCTAssertEqual(error as? CommandConfigError, .invalidReadyPattern("(["))
        }
    }

    func testNoKeysMeansNoReloadAndDefaultStop() throws {
        let resolved = try CommandProviderConfig(run: "x").resolved()
        XCTAssertNil(resolved.keys.reload)
        XCTAssertNil(resolved.keys.restart)
        XCTAssertEqual(resolved.keys.stop.bytes, [0x03])
        XCTAssertEqual(resolved.deviceSources, [ResolvedCommandConfig.fallbackDeviceSource])
    }

    func testLinesFormatTakesPlatformOverride() throws {
        let resolved = try CommandProviderConfig(devices: "list-devices", devicesFormat: .lines, devicesPlatform: .web, run: "x").resolved()
        XCTAssertEqual(resolved.deviceSources.first?.platform, .web)
    }

    func testDevicesWithoutFormatDefaultToLines() throws {
        let resolved = try CommandProviderConfig(devices: "list-devices", run: "x").resolved()
        XCTAssertEqual(resolved.deviceSources.first?.format, .lines)
    }

    func testExpoPresetFillsEverything() throws {
        let resolved = try CommandProviderConfig(preset: .expo).resolved()
        XCTAssertEqual(resolved.deviceSources.map(\.format), [.simctlJSON, .adbDevices])
        XCTAssertEqual(resolved.run.command(for: .ios), "npx expo run:ios --device {device}")
        XCTAssertEqual(resolved.run.command(for: .android), "npx expo run:android --device {device}")
        XCTAssertNil(resolved.run.command(for: .web))
        XCTAssertEqual(resolved.keys.reload?.text, "r")
        XCTAssertEqual(resolved.keys.stop.bytes, [0x03])
        XCTAssertEqual(resolved.readyPattern, "Logs for your project will appear below")
    }

    func testReactNativePresetRunsMetroAfterInstall() throws {
        let resolved = try CommandProviderConfig(preset: .reactNative).resolved()
        XCTAssertEqual(resolved.run.command(for: .ios), "npx react-native run-ios --udid {device} --no-packager && exec npx react-native start")
        XCTAssertEqual(resolved.run.command(for: .android), "npx react-native run-android --deviceId {device} --no-packager && exec npx react-native start")
    }

    func testVitePresetUsesBrowserDevice() throws {
        let resolved = try CommandProviderConfig(preset: .vite).resolved()
        XCTAssertEqual(resolved.deviceSources, [DeviceSource(command: "printf 'browser\\tBrowser\\n'", format: .lines, platform: .web)])
        XCTAssertEqual(resolved.run.command(for: .web), "npm run dev -- --port {port}")
        XCTAssertEqual(resolved.readyPattern, "Local:\\s+(https?://\\S+)")
    }

    func testUserFieldsOverridePresetPerField() throws {
        let resolved = try CommandProviderConfig(
            preset: .expo,
            run: "npx expo run:ios --configuration Release --device {device}",
            keys: CommandKeys(restart: "R"),
            ready: "Waiting on"
        ).resolved()
        XCTAssertEqual(resolved.run.command(for: .android), "npx expo run:ios --configuration Release --device {device}")
        XCTAssertEqual(resolved.keys.reload?.text, "r")
        XCTAssertEqual(resolved.keys.restart?.text, "R")
        XCTAssertEqual(resolved.readyPattern, "Waiting on")
        XCTAssertEqual(resolved.deviceSources.count, 2)
    }

    func testUserDevicesReplacePresetSources() throws {
        let resolved = try CommandProviderConfig(preset: .expo, devices: "adb devices", devicesFormat: .adbDevices).resolved()
        XCTAssertEqual(resolved.deviceSources, [DeviceSource(command: "adb devices", format: .adbDevices, platform: .android)])
    }

    func testEmptyKeyStringDisablesPresetKey() throws {
        let resolved = try CommandProviderConfig(preset: .vite, keys: CommandKeys(reload: "")).resolved()
        XCTAssertNil(resolved.keys.reload)
        XCTAssertEqual(resolved.keys.restart?.text, "r")
    }
}
