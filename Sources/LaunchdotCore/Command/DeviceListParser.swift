import Foundation

public enum DeviceListError: Error, Equatable {
    case invalidSimctlJSON
}

public enum DeviceListParser {
    public static func parse(_ output: String, format: DevicesFormat, platform: DevicePlatform) throws -> [Device] {
        switch format {
        case .simctlJSON: return try parseSimctl(output)
        case .adbDevices: return parseAdb(output)
        case .lines: return parseLines(output, platform: platform)
        }
    }

    private static func parseSimctl(_ output: String) throws -> [Device] {
        guard let list = try? JSONDecoder().decode(SimctlList.self, from: Data(output.utf8)) else {
            throw DeviceListError.invalidSimctlJSON
        }
        var devices: [Device] = []
        for runtime in list.devices.keys.sorted() where runtimeIsIOS(runtime) {
            for entry in list.devices[runtime] ?? [] where entry.state == SimctlToken.bootedState.rawValue && entry.isAvailable != false {
                devices.append(Device(id: entry.udid, name: entry.name, platform: .ios, kind: .simulator))
            }
        }
        return devices
    }

    private static func runtimeIsIOS(_ runtime: String) -> Bool {
        guard let last = runtime.split(separator: ".").last else { return false }
        return last.hasPrefix(SimctlToken.iosRuntimePrefix.rawValue)
    }

    private static func parseAdb(_ output: String) -> [Device] {
        output.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let line = String(rawLine)
            guard !line.hasPrefix(AdbToken.headerPrefix.rawValue), !line.hasPrefix(AdbToken.daemonNoisePrefix.rawValue) else { return nil }
            let fields = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
            guard fields.count >= 2, fields[1] == AdbToken.readyState.rawValue else { return nil }
            let serial = fields[0]
            let model = fields.dropFirst(2)
                .first { $0.hasPrefix(AdbToken.modelPrefix.rawValue) }
                .map { String($0.dropFirst(AdbToken.modelPrefix.rawValue.count)).replacingOccurrences(of: "_", with: " ") }
            return Device(
                id: serial,
                name: model ?? serial,
                platform: .android,
                kind: serial.hasPrefix(AdbToken.emulatorPrefix.rawValue) ? .emulator : .physical
            )
        }
    }

    private static func parseLines(_ output: String, platform: DevicePlatform) -> [Device] {
        let kind: DeviceKind = platform == .web ? .browser : .physical
        return output.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let columns = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            let id = columns[0].trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { return nil }
            let name = columns.count > 1 ? columns[1].trimmingCharacters(in: .whitespaces) : id
            return Device(id: id, name: name.isEmpty ? id : name, platform: platform, kind: kind)
        }
    }
}

private enum SimctlToken: String {
    case bootedState = "Booted"
    case iosRuntimePrefix = "iOS-"
}

private enum AdbToken: String {
    case headerPrefix = "List of devices"
    case daemonNoisePrefix = "*"
    case readyState = "device"
    case modelPrefix = "model:"
    case emulatorPrefix = "emulator-"
}

private struct SimctlList: Decodable {
    let devices: [String: [SimctlEntry]]
}

private struct SimctlEntry: Decodable {
    let udid: String
    let name: String
    let state: String
    let isAvailable: Bool?
}
