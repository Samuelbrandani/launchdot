import Foundation

enum AppPathComponent: String {
    case supportDirectory = "Launchdot"
    case environmentCache = "environment.json"
    case projectCache = "projects.json"
    case deviceCache = "devices-cache.json"
}

enum LaunchEnvironmentKey: String {
    case shell = "SHELL"
    case projectRoots = "LAUNCHDOT_PROJECT_ROOTS"
}

enum AppPaths {
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent(AppPathComponent.supportDirectory.rawValue, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static var environmentCache: URL {
        supportDirectory.appendingPathComponent(AppPathComponent.environmentCache.rawValue)
    }

    static var projectCache: URL {
        supportDirectory.appendingPathComponent(AppPathComponent.projectCache.rawValue)
    }

    static var deviceCache: URL {
        supportDirectory.appendingPathComponent(AppPathComponent.deviceCache.rawValue)
    }
}
