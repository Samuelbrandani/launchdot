import LaunchdotCore
import Observation

@MainActor
final class LogFeed {
    private static let interval: Duration = .milliseconds(100)

    private var cursor = LogTailCursor()
    private weak var log: SessionLog?
    private var filterTask: Task<Void, Never>?
    var onUpdate: (LogTailUpdate) -> Void = { _ in }

    func run(log: SessionLog, filter: String) async {
        self.log = log
        cursor.reset()
        cursor.setFilter(filter)
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        pull(log)
        arm(log, continuation)
        for await _ in changes {
            if Task.isCancelled { break }
            pull(log)
            arm(log, continuation)
            try? await Task.sleep(for: LogFeed.interval)
        }
        continuation.finish()
        filterTask?.cancel()
    }

    func changeFilter(_ text: String) {
        guard let log else { return }
        filterTask?.cancel()
        let snapshot = log.lines.elements
        let total = log.totalLineCount
        filterTask = Task { [weak self] in
            let rendered = await Task.detached(priority: .userInitiated) {
                LogTailCursor.render(snapshot, filter: text, limit: LogTailCursor.defaultVisibleLimit)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.onUpdate(self.cursor.adopt(filter: text, rendered: rendered, total: total))
        }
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
