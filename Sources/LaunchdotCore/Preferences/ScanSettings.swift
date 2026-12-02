import Foundation

public enum ScanSettings {
    public static let depthRange = 1...8

    public static func clampDepth(_ depth: Int) -> Int {
        min(max(depth, depthRange.lowerBound), depthRange.upperBound)
    }

    public static func adding(_ url: URL, to urls: [URL]) -> [URL] {
        let normalized = url.standardizedFileURL
        guard !urls.contains(where: { $0.standardizedFileURL.path == normalized.path }) else { return urls }
        return urls + [normalized]
    }

    public static func removing(_ url: URL, from urls: [URL]) -> [URL] {
        let path = url.standardizedFileURL.path
        return urls.filter { $0.standardizedFileURL.path != path }
    }
}
