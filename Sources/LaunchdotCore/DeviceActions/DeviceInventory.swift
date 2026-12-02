import Foundation

public struct DeviceSnapshot: Equatable, Sendable {
    public let simulators: [Simulator]
    public let adbDevices: [AdbDevice]
    public let avds: [AvdInfo]
    public let runningAvdNames: [String: String]

    public init(simulators: [Simulator], adbDevices: [AdbDevice], avds: [AvdInfo], runningAvdNames: [String: String]) {
        self.simulators = simulators
        self.adbDevices = adbDevices
        self.avds = avds
        self.runningAvdNames = runningAvdNames
    }

    public static let empty = DeviceSnapshot(simulators: [], adbDevices: [], avds: [], runningAvdNames: [:])

    public static func load(from toolbox: DeviceToolbox) async -> DeviceSnapshot {
        async let simulators = (try? await toolbox.simctl.simulators()) ?? []
        async let adbDevices = (try? await toolbox.adb.devices()) ?? []
        async let avds = (try? await toolbox.avd.avds()) ?? []
        let (loadedSimulators, loadedAdbDevices, loadedAvds) = await (simulators, adbDevices, avds)
        var runningAvdNames: [String: String] = [:]
        for device in loadedAdbDevices where device.isEmulator && device.state == .device {
            if let name = try? await toolbox.adb.avdName(serial: device.serial) {
                runningAvdNames[device.serial] = name
            }
        }
        return DeviceSnapshot(simulators: loadedSimulators, adbDevices: loadedAdbDevices, avds: loadedAvds, runningAvdNames: runningAvdNames)
    }
}

public enum DeviceInventory {
    public static func merge(flutterDevices: [Device], snapshot: DeviceSnapshot) -> [Device] {
        var devicesByID: [String: Device] = [:]
        for device in flutterDevices where isMobile(device) {
            devicesByID[device.id] = device
        }
        for adbDevice in snapshot.adbDevices {
            let reported = adbDevice.device
            if let known = devicesByID[reported.id] {
                devicesByID[reported.id] = Device(id: known.id, name: known.name, platform: known.platform, kind: known.kind, state: reported.state)
            } else {
                devicesByID[reported.id] = reported
            }
        }
        for simulator in snapshot.simulators {
            devicesByID[simulator.udid] = simulator.device
        }
        let runningNames = Set(snapshot.runningAvdNames.values)
        for avd in snapshot.avds where !runningNames.contains(avd.name) && devicesByID[avd.name] == nil {
            devicesByID[avd.name] = avd.device
        }
        return devicesByID.values.sorted(by: order)
    }

    private static func isMobile(_ device: Device) -> Bool {
        device.platform == .ios || device.platform == .android
    }

    private static func stateRank(_ state: DeviceState) -> Int {
        switch state {
        case .booted: 0
        case .offline: 1
        case .available: 2
        }
    }

    private static func platformRank(_ platform: DevicePlatform) -> Int {
        platform == .ios ? 0 : 1
    }

    private static func order(_ lhs: Device, _ rhs: Device) -> Bool {
        let lhsRank = (stateRank(lhs.state), platformRank(lhs.platform))
        let rhsRank = (stateRank(rhs.state), platformRank(rhs.platform))
        if lhsRank != rhsRank { return lhsRank < rhsRank }
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return lhs.id < rhs.id
    }
}
