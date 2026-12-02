import LaunchdotCore

extension ManagedProcessKind {
    var title: String {
        switch self {
        case .flutterRun: "flutter run"
        case .flutterTools: "flutter_tools"
        case .dart: "dart"
        case .androidEmulator: "Android emulator"
        case .iosSimulator: "iOS simulator"
        case .other: "process"
        }
    }

    var symbolName: String {
        switch self {
        case .flutterRun, .flutterTools: "bolt.horizontal"
        case .dart: "chevron.left.forwardslash.chevron.right"
        case .androidEmulator: "smartphone"
        case .iosSimulator: "iphone"
        case .other: "gearshape"
        }
    }
}
