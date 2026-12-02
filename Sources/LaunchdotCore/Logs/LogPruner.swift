import Foundation

public struct LogPruner: Sendable {
    public static let retention: Duration = .seconds(7 * 24 * 60 * 60)
    private static let logExtension = "log"

    public static func prune(directory: URL, olderThan age: Duration, now: Date) throws -> Int {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return 0 }
        let cutoff = now.addingTimeInterval(-Double(age.components.seconds))
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = manager.enumerator(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            return 0
        }
        var expired: [URL] = []
        while let url = enumerator.nextObject() as? URL {
            guard url.pathExtension == logExtension else { continue }
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true, let modified = values.contentModificationDate, modified < cutoff else { continue }
            expired.append(url)
        }
        var folders: Set<URL> = []
        for url in expired {
            try manager.removeItem(at: url)
            folders.insert(url.deletingLastPathComponent())
        }
        let rootPath = directory.resolvingSymlinksInPath().standardizedFileURL.path
        for folder in folders where folder.resolvingSymlinksInPath().standardizedFileURL.path != rootPath {
            if (try? manager.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
                try? manager.removeItem(at: folder)
            }
        }
        return expired.count
    }
}

public final class LogPruneScheduler: @unchecked Sendable {
    private static let identifier = "com.launchdot.log-pruning"
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let tolerance: TimeInterval = 60 * 60

    private let directory: URL
    private let scheduler = NSBackgroundActivityScheduler(identifier: LogPruneScheduler.identifier)

    public init(directory: URL) {
        self.directory = directory
    }

    public func start() {
        scheduler.interval = Self.interval
        scheduler.tolerance = Self.tolerance
        scheduler.repeats = true
        scheduler.qualityOfService = .background
        scheduler.schedule { [directory] completion in
            _ = try? LogPruner.prune(directory: directory, olderThan: LogPruner.retention, now: Date())
            completion(.finished)
        }
        Task.detached(priority: .background) { [directory] in
            _ = try? LogPruner.prune(directory: directory, olderThan: LogPruner.retention, now: Date())
        }
    }

    public func stop() {
        scheduler.invalidate()
    }

    @discardableResult
    public func pruneNow(now: Date = Date()) -> Int {
        (try? LogPruner.prune(directory: directory, olderThan: LogPruner.retention, now: now)) ?? 0
    }
}
