import Foundation

public enum ArtifactKind: String, Sendable {
    case apk
    case aab
    case app
    case ipa
}

public struct AppArtifact: Hashable, Identifiable, Sendable {
    public let url: URL
    public let kind: ArtifactKind

    public init?(url: URL) {
        guard let kind = ArtifactKind(rawValue: url.pathExtension.lowercased()) else { return nil }
        self.url = url
        self.kind = kind
    }

    public var id: URL { url }

    public var displayName: String { url.lastPathComponent }

    public func isInstallable(on device: Device, bundletoolAvailable: Bool) -> Bool {
        guard device.state == .booted, DeviceActionSupport.supports(.install(url), on: device) else { return false }
        return kind != .aab || bundletoolAvailable
    }

    public func eligibleDevices(among devices: [Device], bundletoolAvailable: Bool) -> [Device] {
        devices.filter { isInstallable(on: $0, bundletoolAvailable: bundletoolAvailable) }
    }

    func canTarget(_ category: DeviceCategory) -> Bool {
        switch kind {
        case .apk, .aab: category == .emulator || category == .physicalAndroid
        case .app: category == .simulator || category == .physicalIOS
        case .ipa: category == .physicalIOS
        }
    }
}
