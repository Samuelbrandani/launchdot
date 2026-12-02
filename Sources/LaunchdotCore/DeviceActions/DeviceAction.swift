import Foundation

public enum DeviceAction: Hashable, Sendable {
    case boot, shutdown, coldBoot, wipe, delete
    case screenshot, startRecording, stopRecording
    case openDeepLink(URL), setLocation(latitude: Double, longitude: Double)
    case setAppearance(dark: Bool), setNetwork(enabled: Bool)
    case install(URL)
}

public enum DeviceActionResult: Equatable, Sendable { case done, file(URL) }
