import XCTest
import LaunchdotCore

final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        lock.withLock { stored }
    }

    func mutate(_ change: (inout Value) -> Void) {
        lock.withLock { change(&stored) }
    }
}

func eventually(
    timeout: Duration = .seconds(5),
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () async -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while await !condition() {
        if ContinuousClock.now >= deadline {
            XCTFail("Condition not met within \(timeout)", file: file, line: line)
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}

final class FakeRunHandle: RunHandle, @unchecked Sendable {
    let events: AsyncStream<RunEvent>
    private let continuation: AsyncStream<RunEvent>.Continuation
    let reloadCount = LockedValue(0)
    let stopCount = LockedValue(0)

    init() {
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        self.continuation = continuation
    }

    func emit(_ event: RunEvent) {
        continuation.yield(event)
    }

    func hotReload() async throws -> Duration {
        reloadCount.mutate { $0 += 1 }
        continuation.yield(.reloaded(.milliseconds(120)))
        return .milliseconds(120)
    }

    func hotRestart() async throws -> Duration {
        continuation.yield(.reloaded(.milliseconds(120)))
        return .milliseconds(120)
    }

    func stop() async {
        stopCount.mutate { $0 += 1 }
        continuation.yield(.exited(0))
        continuation.finish()
    }
}

final class FakeProvider: Provider, @unchecked Sendable {
    let kind: ProviderKind = .flutter
    private let handles: LockedValue<[FakeRunHandle]>

    init(handles: [FakeRunHandle]) {
        self.handles = LockedValue(handles)
    }

    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        var next: FakeRunHandle?
        handles.mutate { next = $0.removeFirst() }
        return next!
    }
}
