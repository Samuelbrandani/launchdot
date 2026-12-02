import Foundation

public enum PresetDetector {
    private static let manifestFileName = "package.json"

    public static func preset(at root: URL) -> CommandPreset? {
        guard let manifest = manifest(at: root) else { return nil }
        let dependencies = manifest.dependencyNames
        return CommandPreset.detectionOrder.first { dependencies.contains($0.definition.dependencyName) }
    }

    public static func detect(at root: URL) -> DetectedProject? {
        guard let manifest = manifest(at: root), preset(at: root) != nil else { return nil }
        let name = manifest.name ?? root.lastPathComponent
        return .command(name: name, root: root, source: .detected)
    }

    private static func manifest(at root: URL) -> PackageManifest? {
        let url = root.appendingPathComponent(manifestFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PackageManifest.self, from: data)
    }
}

extension CommandProvider: ProjectDetector {
    public func detect(at root: URL) async -> DetectedProject? {
        PresetDetector.detect(at: root)
    }
}

struct PackageManifest: Decodable {
    let name: String?
    let dependencies: [String: String]?
    let devDependencies: [String: String]?

    var dependencyNames: Set<String> {
        Set((dependencies ?? [:]).keys).union((devDependencies ?? [:]).keys)
    }
}
