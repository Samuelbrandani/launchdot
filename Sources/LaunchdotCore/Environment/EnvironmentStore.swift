import Foundation

struct EnvironmentCacheFile: Codable, Equatable {
    let rcFiles: [RCFileStamp]
    let variables: [String: String]
}

public actor EnvironmentStore {
    typealias Capturer = @Sendable (String, Duration) async throws -> [String: String]

    private static let captureTimeout: Duration = .seconds(10)

    private let cacheURL: URL
    private let home: URL
    private let shell: String
    private let timeout: Duration
    private let baseEnvironment: [String: String]
    private let capturer: Capturer
    private var cached: [String: String]?
    private var cachedStamps: [RCFileStamp]?
    private var inflight: Task<Void, Error>?

    public private(set) var lastCaptureDuration: Duration?

    public init(cacheURL: URL, home: URL, shell: String) {
        self.cacheURL = cacheURL
        self.home = home
        self.shell = shell
        self.timeout = Self.captureTimeout
        self.baseEnvironment = ProcessInfo.processInfo.environment
        self.capturer = { shell, timeout in
            try await ShellEnvironmentCapture.capture(shell: shell, timeout: timeout)
        }
    }

    init(
        cacheURL: URL,
        home: URL,
        shell: String,
        timeout: Duration,
        baseEnvironment: [String: String],
        capturer: @escaping Capturer
    ) {
        self.cacheURL = cacheURL
        self.home = home
        self.shell = shell
        self.timeout = timeout
        self.baseEnvironment = baseEnvironment
        self.capturer = capturer
    }

    public func current() async -> [String: String] {
        if let cached { return cached }
        if let file = loadCacheFile() {
            cached = file.variables
            cachedStamps = file.rcFiles
            if file.rcFiles != RCFileStamps.current(home: home) {
                startBackgroundRefresh()
            }
            return file.variables
        }
        _ = try? await refresh()
        if let cached { return cached }
        let fallback = EnvironmentFallback.environment(base: baseEnvironment, home: home)
        cached = fallback
        return fallback
    }

    public func refresh() async throws {
        if let running = inflight {
            try await running.value
            return
        }
        let task = Task { try await performCapture() }
        inflight = task
        defer { inflight = nil }
        try await task.value
    }

    public func refreshIfStale() async {
        guard cachedStamps != RCFileStamps.current(home: home) else { return }
        _ = try? await refresh()
    }

    private func startBackgroundRefresh() {
        Task(priority: .utility) { [weak self] in
            _ = try? await self?.refresh()
        }
    }

    private func performCapture() async throws {
        let stamps = RCFileStamps.current(home: home)
        let clock = ContinuousClock()
        let start = clock.now
        let variables = try await capturer(shell, timeout)
        lastCaptureDuration = start.duration(to: clock.now)
        cached = variables
        cachedStamps = stamps
        storeCacheFile(EnvironmentCacheFile(rcFiles: stamps, variables: variables))
    }

    private func loadCacheFile() -> EnvironmentCacheFile? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(EnvironmentCacheFile.self, from: data)
    }

    private func storeCacheFile(_ file: EnvironmentCacheFile) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }
}
