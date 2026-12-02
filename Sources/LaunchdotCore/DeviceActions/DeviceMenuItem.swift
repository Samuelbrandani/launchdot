import Foundation

public enum DeviceMenuItem: CaseIterable, Hashable, Sendable {
    case boot, shutdown, coldBoot, wipe, delete
    case screenshot, startRecording, stopRecording
    case openDeepLink, setLocation
    case lightMode, darkMode
    case networkOn, networkOff
    case install
    case copyID, copyName

    private static let sampleDeepLink = URL(string: "https://launchdot.invalid")!
    private static let sampleAndroidArtifact = URL(fileURLWithPath: "/launchdot-sample.apk")
    private static let sampleAppleArtifact = URL(fileURLWithPath: "/launchdot-sample.app")

    public var title: String {
        switch self {
        case .boot: "Boot"
        case .shutdown: "Shut down"
        case .coldBoot: "Cold boot"
        case .wipe: "Wipe data"
        case .delete: "Delete"
        case .screenshot: "Screenshot"
        case .startRecording: "Start recording"
        case .stopRecording: "Stop recording"
        case .openDeepLink: "Open deep link…"
        case .setLocation: "Set location…"
        case .lightMode: "Light mode"
        case .darkMode: "Dark mode"
        case .networkOn: "Network on"
        case .networkOff: "Network off"
        case .install: "Install build…"
        case .copyID: "Copy ID"
        case .copyName: "Copy name"
        }
    }

    public var isDestructive: Bool {
        self == .wipe || self == .delete
    }

    public func representativeAction(for device: Device) -> DeviceAction? {
        switch self {
        case .boot: .boot
        case .shutdown: .shutdown
        case .coldBoot: .coldBoot
        case .wipe: .wipe
        case .delete: .delete
        case .screenshot: .screenshot
        case .startRecording: .startRecording
        case .stopRecording: .stopRecording
        case .openDeepLink: .openDeepLink(Self.sampleDeepLink)
        case .setLocation: .setLocation(latitude: 0, longitude: 0)
        case .lightMode: .setAppearance(dark: false)
        case .darkMode: .setAppearance(dark: true)
        case .networkOn: .setNetwork(enabled: true)
        case .networkOff: .setNetwork(enabled: false)
        case .install: .install(device.platform == .android ? Self.sampleAndroidArtifact : Self.sampleAppleArtifact)
        case .copyID, .copyName: nil
        }
    }

    public func isAvailable(on device: Device, isRecording: Bool) -> Bool {
        guard let action = representativeAction(for: device) else { return true }
        guard DeviceActionSupport.supports(action, on: device) else { return false }
        switch self {
        case .boot: return device.state != .booted
        case .shutdown: return device.state == .booted
        case .coldBoot, .wipe, .delete: return true
        case .startRecording: return device.state == .booted && !isRecording
        case .stopRecording: return isRecording
        case .screenshot, .openDeepLink, .setLocation, .lightMode, .darkMode, .networkOn, .networkOff, .install:
            return device.state == .booted
        case .copyID, .copyName: return true
        }
    }
}
