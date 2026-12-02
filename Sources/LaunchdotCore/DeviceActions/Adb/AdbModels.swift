import Foundation

public enum AdbDeviceState: String, Sendable {
    case device
    case offline
    case unauthorized
    case unknown

    init(adbValue: String) {
        self = AdbDeviceState(rawValue: adbValue) ?? .unknown
    }

    var deviceState: DeviceState {
        self == .device ? .booted : .offline
    }
}

public struct AdbDevice: Identifiable, Hashable, Sendable {
    public static let emulatorSerialPrefix = "emulator-"

    public let serial: String
    public let state: AdbDeviceState
    public let model: String?
    public let product: String?
    public let transportID: String?

    public init(serial: String, state: AdbDeviceState, model: String? = nil, product: String? = nil, transportID: String? = nil) {
        self.serial = serial
        self.state = state
        self.model = model
        self.product = product
        self.transportID = transportID
    }

    public var id: String { serial }

    public var isEmulator: Bool { serial.hasPrefix(Self.emulatorSerialPrefix) }

    public var device: Device {
        Device(
            id: serial,
            name: model.map { $0.replacingOccurrences(of: "_", with: " ") } ?? serial,
            platform: .android,
            kind: isEmulator ? .emulator : .physical,
            state: state.deviceState
        )
    }
}

extension Device {
    var hasEmulatorSerial: Bool {
        kind == .emulator && id.hasPrefix(AdbDevice.emulatorSerialPrefix)
    }
}
