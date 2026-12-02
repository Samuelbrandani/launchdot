import Foundation

public struct JavaHomeResolver: Sendable {
    public static let minimumMajorVersion = 17
    private static let javaHomeKey = "JAVA_HOME"
    private static let studioRuntimeSubpath = "Android Studio.app/Contents/jbr/Contents/Home"
    private static let releaseFileName = "release"
    private static let versionKey = "JAVA_VERSION="
    private static let legacyMajorPrefix = "1."

    private let readRelease: @Sendable (String) -> String?

    public init(readRelease: @escaping @Sendable (String) -> String? = JavaHomeResolver.readReleaseFile) {
        self.readRelease = readRelease
    }

    public func environment(for environment: [String: String]) -> [String: String] {
        let candidates = [environment[Self.javaHomeKey]].compactMap { $0 } + Self.studioRuntimes(home: environment["HOME"])
        guard let home = candidates.first(where: isNewEnough) else { return environment }
        var updated = environment
        updated[Self.javaHomeKey] = home
        return updated
    }

    public static func majorVersion(inRelease text: String) -> Int? {
        guard let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(versionKey) }) else { return nil }
        var version = line.dropFirst(versionKey.count).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        if version.hasPrefix(legacyMajorPrefix) {
            version = String(version.dropFirst(legacyMajorPrefix.count))
        }
        let digits = version.prefix { $0.isNumber }
        return Int(digits)
    }

    public static let readReleaseFile: @Sendable (String) -> String? = { home in
        try? String(contentsOfFile: (home as NSString).appendingPathComponent(releaseFileName), encoding: .utf8)
    }

    private func isNewEnough(_ home: String) -> Bool {
        guard let text = readRelease(home), let major = Self.majorVersion(inRelease: text) else { return false }
        return major >= Self.minimumMajorVersion
    }

    private static func studioRuntimes(home: String?) -> [String] {
        var folders = ["/Applications"]
        if let home {
            folders.append((home as NSString).appendingPathComponent("Applications"))
        }
        return folders.map { ($0 as NSString).appendingPathComponent(studioRuntimeSubpath) }
    }
}
