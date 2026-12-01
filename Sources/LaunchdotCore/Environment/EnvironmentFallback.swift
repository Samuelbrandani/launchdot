import Foundation

public enum EnvironmentFallback {
    private static let pathKey = "PATH"
    private static let pathSeparator = ":"
    private static let systemPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    static func extraDirectories(home: URL) -> [String] {
        [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            home.appendingPathComponent(".local/bin").path,
            home.appendingPathComponent("fvm/default/bin").path
        ]
    }

    public static func environment(base: [String: String], home: URL) -> [String: String] {
        var environment = base
        var directories = (base[pathKey] ?? systemPath).split(separator: Character(pathSeparator)).map(String.init)
        for directory in extraDirectories(home: home) where !directories.contains(directory) {
            directories.append(directory)
        }
        environment[pathKey] = directories.joined(separator: pathSeparator)
        return environment
    }
}
