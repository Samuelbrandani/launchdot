import Foundation

public struct FlutterProjectDetector: Sendable {
    static let defaultTargetName = "default"
    private static let pubspecFileName = "pubspec.yaml"
    private static let libDirectory = "lib"
    private static let defaultEntryFileName = "main.dart"
    private static let entryPrefix = "main_"
    private static let entrySuffix = ".dart"
    private static let gradleFiles = ["android/app/build.gradle", "android/app/build.gradle.kts"]

    public init() {}

    public func detect(at root: URL) -> DetectedProject? {
        let pubspec = root.appendingPathComponent(Self.pubspecFileName)
        guard let text = try? String(contentsOf: pubspec, encoding: .utf8),
              let manifest = PubspecManifest.parse(text),
              manifest.dependsOnFlutter
        else { return nil }
        let project = Project(
            name: root.lastPathComponent,
            root: root,
            provider: .flutter,
            usesFVM: FVMResolver.hasConfig(near: root)
        )
        return DetectedProject(project: project, targets: targets(in: root), source: .detected)
    }

    func targets(in directory: URL) -> [Target] {
        let flavors = flavorNames(in: directory)
        let entries = entryNames(in: directory)
        var targets: [Target] = []
        if flavors.isEmpty, hasDefaultEntry(in: directory) {
            targets.append(Target(name: Self.defaultTargetName))
        }
        for name in entries {
            targets.append(Target(
                name: name,
                flavor: flavors.contains(name) ? name : nil,
                entry: "\(Self.libDirectory)/\(Self.entryPrefix)\(name)\(Self.entrySuffix)"
            ))
        }
        for flavor in flavors where !entries.contains(flavor) {
            targets.append(Target(name: flavor, flavor: flavor))
        }
        return targets.isEmpty ? [Target(name: Self.defaultTargetName)] : targets
    }

    private func hasDefaultEntry(in directory: URL) -> Bool {
        let entry = directory
            .appendingPathComponent(Self.libDirectory)
            .appendingPathComponent(Self.defaultEntryFileName)
        return FileManager.default.fileExists(atPath: entry.path)
    }

    private func entryNames(in directory: URL) -> [String] {
        let lib = directory.appendingPathComponent(Self.libDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: lib.path)) ?? []
        return files
            .compactMap { file -> String? in
                guard file.hasPrefix(Self.entryPrefix), file.hasSuffix(Self.entrySuffix) else { return nil }
                let name = String(file.dropFirst(Self.entryPrefix.count).dropLast(Self.entrySuffix.count))
                return name.isEmpty ? nil : name
            }
            .sorted()
    }

    private func flavorNames(in directory: URL) -> [String] {
        var names: [String] = []
        for gradleFile in Self.gradleFiles {
            let url = directory.appendingPathComponent(gradleFile)
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for name in GradleFlavorParser.flavorNames(in: source) where !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }
}
