import Foundation

struct PresetDefinition: Sendable {
    struct Keys: Sendable {
        let reload: String
        let restart: String
        let stop: String
    }

    let dependencyName: String
    let deviceSources: [DeviceSource]
    let run: RunCommands
    let keys: Keys
    let readyPattern: String
}

extension CommandPreset {
    static let detectionOrder: [CommandPreset] = [.expo, .reactNative, .vite]

    private static let simulatorSource = DeviceSource(
        command: "xcrun simctl list devices booted -j",
        format: .simctlJSON,
        platform: .ios
    )
    private static let androidSource = DeviceSource(
        command: "adb devices -l",
        format: .adbDevices,
        platform: .android
    )
    private static let browserSource = DeviceSource(
        command: "printf 'browser\\tBrowser\\n'",
        format: .lines,
        platform: .web
    )

    var definition: PresetDefinition {
        switch self {
        case .expo:
            return PresetDefinition(
                dependencyName: "expo",
                deviceSources: [Self.simulatorSource, Self.androidSource],
                run: RunCommands(perPlatform: [
                    .ios: "npx expo run:ios --device {device}",
                    .android: "npx expo run:android --device {device}"
                ]),
                keys: PresetDefinition.Keys(reload: "r", restart: "r", stop: "^C"),
                readyPattern: "Logs for your project will appear below"
            )
        case .reactNative:
            return PresetDefinition(
                dependencyName: "react-native",
                deviceSources: [Self.simulatorSource, Self.androidSource],
                run: RunCommands(perPlatform: [
                    .ios: "npx react-native run-ios --udid {device} --no-packager && exec npx react-native start",
                    .android: "npx react-native run-android --deviceId {device} --no-packager && exec npx react-native start"
                ]),
                keys: PresetDefinition.Keys(reload: "r", restart: "r", stop: "^C"),
                readyPattern: "Dev server ready|Welcome to Metro"
            )
        case .vite:
            return PresetDefinition(
                dependencyName: "vite",
                deviceSources: [Self.browserSource],
                run: RunCommands(universal: "npm run dev -- --port {port}"),
                keys: PresetDefinition.Keys(reload: "r", restart: "r", stop: "^C"),
                readyPattern: "Local:\\s+(https?://\\S+)"
            )
        }
    }
}
