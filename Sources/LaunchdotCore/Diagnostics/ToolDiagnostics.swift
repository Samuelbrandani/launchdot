import Foundation

public enum Tool: String, CaseIterable, Hashable, Sendable {
    case flutter
    case fvm
    case adb
    case emulator
    case avdmanager
    case xcrun
    case bundletool

    public var title: String { rawValue }

    public var disables: [ToolFeature] {
        switch self {
        case .flutter: [.runFlutterProjects, .flutterDevices]
        case .fvm: [.fvmPinnedSDK]
        case .adb: [.androidDeviceActions, .androidInstall]
        case .emulator: [.androidEmulatorBoot]
        case .avdmanager: [.androidEmulatorManagement]
        case .xcrun: [.iosSimulators, .iosDeviceInstall]
        case .bundletool: [.aabInstall]
        }
    }

    var externalTool: ExternalTool? {
        switch self {
        case .adb: .adb
        case .emulator: .emulator
        case .avdmanager: .avdmanager
        case .xcrun: .xcrun
        case .bundletool: .bundletool
        case .flutter, .fvm: nil
        }
    }
}

public enum ToolFeature: String, CaseIterable, Hashable, Sendable {
    case runFlutterProjects
    case flutterDevices
    case fvmPinnedSDK
    case androidDeviceActions
    case androidInstall
    case androidEmulatorBoot
    case androidEmulatorManagement
    case iosSimulators
    case iosDeviceInstall
    case aabInstall

    public var title: String {
        switch self {
        case .runFlutterProjects: "Run Flutter projects"
        case .flutterDevices: "Flutter device discovery"
        case .fvmPinnedSDK: "Projects pinned with .fvmrc"
        case .androidDeviceActions: "Android screenshot, recording, deep link and network actions"
        case .androidInstall: "Install .apk on Android devices"
        case .androidEmulatorBoot: "Boot, cold boot and wipe Android emulators"
        case .androidEmulatorManagement: "Create and delete Android emulators"
        case .iosSimulators: "iOS simulator control"
        case .iosDeviceInstall: "Install on iOS simulators and devices"
        case .aabInstall: "Install .aab builds"
        }
    }
}

public struct ToolReport: Equatable, Sendable {
    public let tool: Tool
    public let resolvedPath: String?

    public init(tool: Tool, resolvedPath: String?) {
        self.tool = tool
        self.resolvedPath = resolvedPath
    }

    public var isAvailable: Bool { resolvedPath != nil }

    public var disabledFeatures: [ToolFeature] {
        isAvailable ? [] : tool.disables
    }
}

public protocol FileChecking: Sendable {
    func isExecutableFile(atPath path: String) -> Bool
}

public struct FileManagerChecker: FileChecking {
    public init() {}

    public func isExecutableFile(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }
}

private enum DiagnosticsEnvironmentKey: String {
    case path = "PATH"
}

public enum ToolDiagnostics {
    public static func evaluate(environment: [String: String], files: any FileChecking) -> [ToolReport] {
        let locator = ToolLocator(environment: environment, isExecutable: { files.isExecutableFile(atPath: $0) })
        return Tool.allCases.map { tool in
            ToolReport(tool: tool, resolvedPath: resolve(tool, environment: environment, files: files, locator: locator))
        }
    }

    public static func disabledFeatures(in reports: [ToolReport]) -> [ToolFeature] {
        var seen = Set<ToolFeature>()
        var ordered: [ToolFeature] = []
        for feature in reports.flatMap(\.disabledFeatures) where seen.insert(feature).inserted {
            ordered.append(feature)
        }
        return ordered
    }

    private static func resolve(
        _ tool: Tool,
        environment: [String: String],
        files: any FileChecking,
        locator: ToolLocator
    ) -> String? {
        if let external = tool.externalTool {
            return locator.locate(external)?.path
        }
        return (environment[DiagnosticsEnvironmentKey.path.rawValue] ?? "")
            .split(separator: ":")
            .map { "\($0)/\(tool.rawValue)" }
            .first { files.isExecutableFile(atPath: $0) }
    }
}
