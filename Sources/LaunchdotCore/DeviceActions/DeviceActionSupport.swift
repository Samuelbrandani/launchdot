import Foundation

enum DeviceCategory: Equatable {
    case simulator
    case emulator
    case physicalAndroid
    case physicalIOS
    case unsupported

    init(_ device: Device) {
        switch (device.platform, device.kind) {
        case (.ios, .simulator): self = .simulator
        case (.ios, .physical): self = .physicalIOS
        case (.android, .emulator): self = .emulator
        case (.android, .physical): self = .physicalAndroid
        default: self = .unsupported
        }
    }
}

public enum DeviceActionSupport {
    public static func supports(_ action: DeviceAction, on device: Device) -> Bool {
        let category = DeviceCategory(device)
        switch action {
        case .boot, .shutdown, .wipe, .delete, .setLocation:
            return category == .simulator || category == .emulator
        case .coldBoot:
            return category == .emulator
        case .screenshot, .startRecording, .stopRecording, .openDeepLink, .setAppearance:
            return category == .simulator || category == .emulator || category == .physicalAndroid
        case .setNetwork:
            return category == .emulator || category == .physicalAndroid
        case .install(let url):
            return AppArtifact(url: url)?.canTarget(category) ?? false
        }
    }
}
