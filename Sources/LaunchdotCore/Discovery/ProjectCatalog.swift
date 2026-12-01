import Foundation

private struct ScanJob: Sendable {
    let folder: URL
    let maxDepth: Int
}

private struct SubtreeScan: Sendable {
    let folder: URL
    let results: [FolderResult]
}

public actor ProjectCatalog {
    private let roots: [URL]
    private var extraFolders: [URL]
    private let detectors: [any ProjectDetector]
    private let cacheURL: URL
    private let scanDepth: Int
    private var byFolder: [String: [DetectedProject]]
    private var failuresByFolder: [String: ConfigFailure] = [:]
    private var snapshot: [DetectedProject]
    private var continuations: [UUID: AsyncStream<[DetectedProject]>.Continuation] = [:]

    public init(roots: [URL], extraProjects: [URL], detectors: [any ProjectDetector], cacheURL: URL, scanDepth: Int) {
        self.roots = roots.map(Self.normalized)
        self.extraFolders = extraProjects.map(Self.normalized)
        self.detectors = detectors
        self.cacheURL = cacheURL
        self.scanDepth = scanDepth
        let cached = CatalogCache.load(from: cacheURL)
        self.byFolder = Dictionary(grouping: cached, by: { $0.project.root.path })
        self.snapshot = Self.sorted(cached)
    }

    public var entries: [DetectedProject] { snapshot }

    public var configFailures: [ConfigFailure] {
        failuresByFolder.values.sorted { $0.folder.path < $1.folder.path }
    }

    public func updates() -> AsyncStream<[DetectedProject]> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: [DetectedProject].self, bufferingPolicy: .bufferingNewest(1))
        continuation.yield(snapshot)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }
        return stream
    }

    public func scan() async {
        let jobs = (roots + extraFolders).map { ScanJob(folder: $0, maxDepth: scanDepth) }
        let scans = await runScans(jobs)
        byFolder = [:]
        failuresByFolder = [:]
        for scan in scans {
            scan.results.forEach(record)
        }
        commit()
    }

    public func add(folder: URL) async {
        let normalized = Self.normalized(folder)
        if !extraFolders.contains(normalized) {
            extraFolders.append(normalized)
        }
        await replaceSubtrees(of: [ScanJob(folder: normalized, maxDepth: scanDepth)])
    }

    private func replaceSubtrees(of jobs: [ScanJob]) async {
        let scans = await runScans(jobs)
        for scan in scans {
            removeSubtree(at: scan.folder.path)
            scan.results.forEach(record)
        }
        commit()
    }

    private func runScans(_ jobs: [ScanJob]) async -> [SubtreeScan] {
        let scanner = ProjectScanner(detectors: detectors)
        return await Task.detached(priority: .utility) {
            var scans: [SubtreeScan] = []
            for job in jobs {
                let results = await scanner.scan(root: job.folder, maxDepth: job.maxDepth)
                scans.append(SubtreeScan(folder: job.folder, results: results))
            }
            return scans
        }.value
    }

    private func record(_ result: FolderResult) {
        let key = result.folder.path
        byFolder[key] = result.projects.isEmpty ? nil : result.projects
        failuresByFolder[key] = result.failure
    }

    private func removeSubtree(at path: String) {
        let prefix = path + "/"
        for key in byFolder.keys where key == path || key.hasPrefix(prefix) {
            byFolder[key] = nil
        }
        for key in failuresByFolder.keys where key == path || key.hasPrefix(prefix) {
            failuresByFolder[key] = nil
        }
    }

    private func commit() {
        let updated = Self.sorted(byFolder.values.flatMap { $0 })
        guard updated != snapshot else { return }
        snapshot = updated
        CatalogCache.store(updated, to: cacheURL)
        for continuation in continuations.values {
            continuation.yield(updated)
        }
    }

    private func removeContinuation(_ id: UUID) {
        continuations[id] = nil
    }

    private static func normalized(_ url: URL) -> URL {
        url.canonicalFolder
    }

    private static func sorted(_ entries: [DetectedProject]) -> [DetectedProject] {
        entries.sorted { lhs, rhs in
            (lhs.project.name.lowercased(), lhs.project.id) < (rhs.project.name.lowercased(), rhs.project.id)
        }
    }
}
