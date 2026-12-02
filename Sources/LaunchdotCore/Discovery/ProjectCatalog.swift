import Foundation

private struct ScanJob: Sendable {
    let folder: URL
    let maxDepth: Int
    let underDetectedCommand: Bool

    init(folder: URL, maxDepth: Int, underDetectedCommand: Bool = false) {
        self.folder = folder
        self.maxDepth = maxDepth
        self.underDetectedCommand = underDetectedCommand
    }
}

private struct SubtreeScan: Sendable {
    let folder: URL
    let results: [FolderResult]
}

private enum CatalogOperation: Sendable {
    case scanAll
    case replaceSubtree(URL)
    case applyChanges([ChangeEvent])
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
    private var overrides: ProjectOverrides
    private var published: [DetectedProject]
    private var continuations: [UUID: AsyncStream<[DetectedProject]>.Continuation] = [:]
    private var tail: Task<Void, Never>?
    private static let watchLatency: TimeInterval = 2.0
    private var watcher: FSEventsWatcher?

    public init(roots: [URL], extraProjects: [URL], detectors: [any ProjectDetector], cacheURL: URL, scanDepth: Int, overrides: ProjectOverrides = .empty) {
        self.roots = roots.map(Self.normalized)
        self.extraFolders = extraProjects.map(Self.normalized)
        self.detectors = detectors
        self.cacheURL = cacheURL
        self.scanDepth = scanDepth
        let cached = CatalogCache.load(from: cacheURL)
        self.byFolder = Dictionary(grouping: cached, by: { $0.project.root.path })
        self.snapshot = Self.sorted(cached)
        self.overrides = overrides
        self.published = overrides.applied(to: self.snapshot)
    }

    public var entries: [DetectedProject] { published }

    public func setOverrides(_ overrides: ProjectOverrides) {
        guard overrides != self.overrides else { return }
        self.overrides = overrides
        publish()
    }

    public var configFailures: [ConfigFailure] {
        failuresByFolder.values.sorted { $0.folder.path < $1.folder.path }
    }

    public func updates() -> AsyncStream<[DetectedProject]> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: [DetectedProject].self, bufferingPolicy: .bufferingNewest(1))
        continuation.yield(published)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }
        return stream
    }

    public func scan() async {
        await enqueue(.scanAll)
    }

    public func add(folder: URL) async {
        let normalized = Self.normalized(folder)
        if !extraFolders.contains(normalized) {
            extraFolders.append(normalized)
        }
        await enqueue(.replaceSubtree(normalized))
        if watcher != nil {
            startWatching()
        }
    }

    public func startWatching() {
        stopWatching()
        let paths = (roots + extraFolders).map(\.path)
        guard !paths.isEmpty else { return }
        let created = FSEventsWatcher(paths: paths, latency: Self.watchLatency) { [weak self] changes in
            Task { await self?.handle(changes: changes) }
        }
        guard created.start() else { return }
        watcher = created
    }

    public func stopWatching() {
        watcher?.stop()
        watcher = nil
    }

    func handle(changes: [ChangeEvent]) async {
        await enqueue(.applyChanges(changes))
    }

    private func enqueue(_ operation: CatalogOperation) async {
        let previous = tail
        let task = Task {
            await previous?.value
            await self.perform(operation)
        }
        tail = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func perform(_ operation: CatalogOperation) async {
        guard !Task.isCancelled else { return }
        switch operation {
        case .scanAll:
            await scanAll()
        case .replaceSubtree(let folder):
            await replaceSubtrees(of: [ScanJob(folder: folder, maxDepth: scanDepth)])
        case .applyChanges(let changes):
            await apply(changes)
        }
    }

    private func apply(_ changes: [ChangeEvent]) async {
        let plans = WatchChangePlanner.plan(
            changes: changes,
            roots: roots + extraFolders,
            knownProjectFolders: Set(byFolder.keys).union(failuresByFolder.keys),
            maxDepth: scanDepth
        )
        guard !plans.isEmpty else { return }
        await replaceSubtrees(of: plans.map {
            ScanJob(folder: $0.folder, maxDepth: $0.remainingDepth, underDetectedCommand: isBelowDetectedCommand($0.folder.path))
        })
    }

    private func isBelowDetectedCommand(_ path: String) -> Bool {
        var candidate = (path as NSString).deletingLastPathComponent
        while candidate.count > 1 {
            if byFolder[candidate]?.areDetectedCommands == true { return true }
            candidate = (candidate as NSString).deletingLastPathComponent
        }
        return false
    }

    private func scanAll() async {
        let signpost = Signposts.begin(.projectScan)
        defer { Signposts.end(signpost) }
        let jobs = (roots + extraFolders).map { ScanJob(folder: $0, maxDepth: scanDepth) }
        let scans = await runScans(jobs)
        guard !Task.isCancelled else { return }
        byFolder = [:]
        failuresByFolder = [:]
        for scan in scans {
            scan.results.forEach(record)
        }
        commit()
    }

    private func replaceSubtrees(of jobs: [ScanJob]) async {
        let scans = await runScans(withNestedScanFolders(jobs))
        guard !Task.isCancelled else { return }
        for scan in scans {
            removeSubtree(at: scan.folder.path)
            scan.results.forEach(record)
        }
        commit()
    }

    private func withNestedScanFolders(_ jobs: [ScanJob]) -> [ScanJob] {
        var scheduled = Set(jobs.map(\.folder.path))
        var expanded = jobs
        for job in jobs {
            let prefix = job.folder.path + "/"
            for nested in roots + extraFolders where nested.path.hasPrefix(prefix) && !scheduled.contains(nested.path) {
                scheduled.insert(nested.path)
                expanded.append(ScanJob(folder: nested, maxDepth: scanDepth))
            }
        }
        return expanded
    }

    private func runScans(_ jobs: [ScanJob]) async -> [SubtreeScan] {
        let scanner = ProjectScanner(detectors: detectors)
        let walk = Task.detached(priority: .utility) {
            var scans: [SubtreeScan] = []
            for job in jobs {
                guard !Task.isCancelled else { break }
                let results = await scanner.scan(root: job.folder, maxDepth: job.maxDepth, underDetectedCommand: job.underDetectedCommand)
                scans.append(SubtreeScan(folder: job.folder, results: results))
            }
            return scans
        }
        return await withTaskCancellationHandler {
            await walk.value
        } onCancel: {
            walk.cancel()
        }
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
        publish()
    }

    private func publish() {
        let visible = overrides.applied(to: snapshot)
        guard visible != published else { return }
        published = visible
        for continuation in continuations.values {
            continuation.yield(visible)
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
