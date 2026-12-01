import Foundation

enum FVMConfig {
    private static let fileName = ".fvmrc"
    private static let filesystemRoot = "/"

    private struct File: Decodable {
        let flutter: String
    }

    static func pinnedVersion(from directory: URL, upTo root: URL) -> String? {
        var current = directory.standardizedFileURL
        let stop = root.standardizedFileURL
        while true {
            let candidate = current.appendingPathComponent(fileName)
            if let data = try? Data(contentsOf: candidate),
               let file = try? JSONDecoder().decode(File.self, from: data),
               !file.flutter.isEmpty,
               !file.flutter.contains("/") {
                return file.flutter
            }
            if current.path == stop.path || current.path == filesystemRoot {
                return nil
            }
            current = current.deletingLastPathComponent()
        }
    }
}
