import Foundation

public enum CommandConfigError: Error, Equatable {
    case missingRunCommand
    case invalidReadyPattern(String)
}

public struct DeviceSource: Hashable, Sendable {
    public let command: String
    public let format: DevicesFormat
    public let platform: DevicePlatform

    public init(command: String, format: DevicesFormat, platform: DevicePlatform) {
        self.command = command
        self.format = format
        self.platform = platform
    }
}

public struct RunCommands: Hashable, Sendable {
    public let universal: String?
    public let perPlatform: [DevicePlatform: String]

    public init(universal: String? = nil, perPlatform: [DevicePlatform: String] = [:]) {
        self.universal = universal
        self.perPlatform = perPlatform
    }

    public func command(for platform: DevicePlatform) -> String? {
        perPlatform[platform] ?? universal
    }

    public var isEmpty: Bool { universal == nil && perPlatform.isEmpty }
}

public struct ResolvedKeys: Hashable, Sendable {
    public let reload: KeySequence?
    public let restart: KeySequence?
    public let stop: KeySequence
}

public struct ResolvedCommandConfig: Hashable, Sendable {
    public static let defaultStopKey = KeySequence("^C")!
    public static let fallbackDeviceSource = DeviceSource(
        command: "printf 'local\\tLocal\\n'",
        format: .lines,
        platform: .unknown
    )

    public let deviceSources: [DeviceSource]
    public let run: RunCommands
    public let keys: ResolvedKeys
    public let readyPattern: String?
}

extension CommandProviderConfig {
    public func resolved() throws -> ResolvedCommandConfig {
        let base = preset?.definition
        let run = self.run.map { RunCommands(universal: $0) } ?? base?.run ?? RunCommands()
        guard !run.isEmpty else { throw CommandConfigError.missingRunCommand }

        let readyPattern = ready ?? base?.readyPattern
        if let readyPattern {
            do {
                _ = try NSRegularExpression(pattern: readyPattern)
            } catch {
                throw CommandConfigError.invalidReadyPattern(readyPattern)
            }
        }

        return ResolvedCommandConfig(
            deviceSources: deviceSources(fallingBackTo: base),
            run: run,
            keys: ResolvedKeys(
                reload: (keys?.reload ?? base?.keys.reload).flatMap(KeySequence.init),
                restart: (keys?.restart ?? base?.keys.restart).flatMap(KeySequence.init),
                stop: (keys?.stop ?? base?.keys.stop).flatMap(KeySequence.init) ?? ResolvedCommandConfig.defaultStopKey
            ),
            readyPattern: readyPattern
        )
    }

    private func deviceSources(fallingBackTo base: PresetDefinition?) -> [DeviceSource] {
        if let devices {
            let format = devicesFormat ?? .lines
            return [DeviceSource(command: devices, format: format, platform: format.defaultPlatform(override: devicesPlatform))]
        }
        if let base {
            return base.deviceSources
        }
        return [ResolvedCommandConfig.fallbackDeviceSource]
    }
}

extension DevicesFormat {
    func defaultPlatform(override: DevicePlatform?) -> DevicePlatform {
        switch self {
        case .simctlJSON: return .ios
        case .adbDevices: return .android
        case .lines: return override ?? .unknown
        }
    }
}
