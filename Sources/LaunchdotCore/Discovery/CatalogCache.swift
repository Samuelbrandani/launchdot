import Foundation

struct CatalogCacheFile: Codable, Equatable {
    static let currentVersion = 1

    let version: Int
    let entries: [DetectedProject]
}

enum CatalogCache {
    static func load(from url: URL) -> [DetectedProject] {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(CatalogCacheFile.self, from: data),
              file.version == CatalogCacheFile.currentVersion
        else { return [] }
        return file.entries
    }

    static func store(_ entries: [DetectedProject], to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let file = CatalogCacheFile(version: CatalogCacheFile.currentVersion, entries: entries)
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
