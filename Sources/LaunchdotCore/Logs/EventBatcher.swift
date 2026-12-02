public actor EventBatcher {
    public static let defaultInterval: Duration = .milliseconds(50)
    public static let defaultMaxEvents = 1_000

    public nonisolated let batches: AsyncStream<[RunEvent]>
    private let continuation: AsyncStream<[RunEvent]>.Continuation
    private let interval: Duration
    private let maxEvents: Int
    private var pending: [RunEvent] = []
    private var flushTask: Task<Void, Never>?
    private var isFinished = false

    public init(interval: Duration = EventBatcher.defaultInterval, maxEvents: Int = EventBatcher.defaultMaxEvents) {
        let (stream, continuation) = AsyncStream.makeStream(of: [RunEvent].self, bufferingPolicy: .unbounded)
        batches = stream
        self.continuation = continuation
        self.interval = interval
        self.maxEvents = maxEvents
    }

    public func add(_ event: RunEvent) {
        guard !isFinished else { return }
        pending.append(event)
        if event.isUrgent || pending.count >= maxEvents {
            flush()
        } else if flushTask == nil {
            scheduleFlush()
        }
    }

    public func finish() {
        guard !isFinished else { return }
        flush()
        isFinished = true
        continuation.finish()
    }

    private func scheduleFlush() {
        flushTask = Task { [interval] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            self.flush()
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = []
        continuation.yield(batch)
    }
}
