import Foundation

public enum DevicesFormat: String, Codable, Sendable {
    case simctlJSON = "simctl-json"
    case adbDevices = "adb-devices"
    case lines
}

public enum CommandPreset: String, Codable, CaseIterable, Sendable {
    case expo
    case reactNative = "react-native"
    case vite
}

public struct CommandKeys: Codable, Hashable, Sendable {
    public var reload: String?
    public var restart: String?
    public var stop: String?

    public init(reload: String? = nil, restart: String? = nil, stop: String? = nil) {
        self.reload = reload
        self.restart = restart
        self.stop = stop
    }
}

public struct CommandProviderConfig: Codable, Hashable, Sendable {
    public var preset: CommandPreset?
    public var devices: String?
    public var devicesFormat: DevicesFormat?
    public var devicesPlatform: DevicePlatform?
    public var run: String?
    public var keys: CommandKeys?
    public var ready: String?

    public init(
        preset: CommandPreset? = nil,
        devices: String? = nil,
        devicesFormat: DevicesFormat? = nil,
        devicesPlatform: DevicePlatform? = nil,
        run: String? = nil,
        keys: CommandKeys? = nil,
        ready: String? = nil
    ) {
        self.preset = preset
        self.devices = devices
        self.devicesFormat = devicesFormat
        self.devicesPlatform = devicesPlatform
        self.run = run
        self.keys = keys
        self.ready = ready
    }
}
