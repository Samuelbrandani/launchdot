enum FlutterPlatformType: String, Decodable, Sendable {
    case android
    case ios
    case web
    case macos
    case linux
    case windows
    case fuchsia
    case custom

    var devicePlatform: DevicePlatform {
        switch self {
        case .android: return .android
        case .ios: return .ios
        case .web: return .web
        case .macos: return .macos
        case .linux: return .linux
        case .windows: return .windows
        case .fuchsia, .custom: return .unknown
        }
    }
}

enum FlutterDeviceCategory: String, Decodable, Sendable {
    case web
    case desktop
    case mobile
}
