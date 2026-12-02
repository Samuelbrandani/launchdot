import Foundation

public enum ControlPaths {
    public static let appBundleIdentifier = "com.samuelbrandani.launchdot"

    public static func socketURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/Launchdot/launchdot.sock")
    }
}
