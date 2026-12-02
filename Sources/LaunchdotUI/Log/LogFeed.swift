import LaunchdotCore
import Observation

@MainActor
final class LogFeed {
    typealias Renderer = @Sendable ([String], String, Int) -> [LogTailLine]

    private static let interval: Duration = .milliseconds(100)
    nonisolated static let defaultDebounce: Duration = .milliseconds(150)

    private let render: Renderer
    private let debounce: Duration
    private var cursor = LogTailCursor()
    private weak var log: SessionLog?
    private var generation = 0
    private var filterTask: Task<Void, Never>?
    private var filterGeneration = 0
    var onUpdate: (LogTailUpdate) -> Void = { _ in }

    init(debounce: Duration = LogFeed.defaultDebounce, render: @escaping Renderer = { LogTailCursor.render($0, filter: $1, limit: $2) }) {
        self.debounce = debounce
        self.render = render
    }

    func run(log: SessionLog, filter: String) async {
        filterTask?.cancel()
        filterTask = nil
        generation += 1
        let runGeneration = generation
        self.log = log
        cursor.reset()
        cursor.setFilter(filter)
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        pull(log)
        arm(log, continuation)
        for await _ in changes {
            if Task.isCancelled || generation != runGeneration { break }
            pull(log)
            arm(log, continuation)
            try? await Task.sleep(for: LogFeed.interval)
        }
        continuation.finish()
        guard generation == runGeneration else { return }
        if filterGeneration == runGeneration {
            filterTask?.cancel()
            filterTask = nil
        }
        self.log = nil
    }

    func changeFilter(_ text: String) {
        guard let log else { return }
        filterTask?.cancel()
        let owner = generation
        filterGeneration = owner
        let debounce = debounce
        let render = render
        filterTask = Task { [weak self, weak log] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, let self, let log, self.isCurrent(log, owner) else { return }
            let snapshot = log.lines.elements
            let total = log.totalLineCount
            let rendered = await Task.detached(priority: .userInitiated) {
                render(snapshot, text, LogTailCursor.defaultVisibleLimit)
            }.value
            guard !Task.isCancelled, self.isCurrent(log, owner) else { return }
            self.onUpdate(self.cursor.adopt(filter: text, rendered: rendered, total: total))
            self.pull(log)
        }
    }

    private func isCurrent(_ log: SessionLog, _ owner: Int) -> Bool {
        generation == owner && self.log === log
    }

    private func pull(_ log: SessionLog) {
        if let update = cursor.update(buffer: log.lines, total: log.totalLineCount) {
            onUpdate(update)
        }
    }

    private func arm(_ log: SessionLog, _ continuation: AsyncStream<Void>.Continuation) {
        withObservationTracking {
            _ = log.totalLineCount
        } onChange: {
            continuation.yield()
        }
    }
}
