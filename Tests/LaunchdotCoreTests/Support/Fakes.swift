import Foundation
@testable import LaunchdotCore

final class FakeRunHandle: RunHandle, @unchecked Sendable {
    let events: AsyncStream<RunEvent>
    private let continuation: AsyncStream<RunEvent>.Continuation
    let reloadDuration: Duration
    let stopCount = LockedValue(0)
    let reloadCount = LockedValue(0)

    init(reloadDuration: Duration = .milliseconds(120)) {
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        self.continuation = continuation
        self.reloadDuration = reloadDuration
    }

    func emit(_ event: RunEvent) {
        continuation.yield(event)
    }

    func hotReload() async throws -> Duration {
        reloadCount.mutate { $0 += 1 }
        continuation.yield(.reloaded(reloadDuration))
        return reloadDuration
    }

    func hotRestart() async throws -> Duration {
        continuation.yield(.reloaded(reloadDuration))
        return reloadDuration
    }

    func stop() async {
        stopCount.mutate { $0 += 1 }
        continuation.yield(.exited(0))
        continuation.finish()
    }
}

final class FakeProvider: Provider, @unchecked Sendable {
    let kind: ProviderKind = .flutter
    private let handles: LockedValue<[any RunHandle]>

    init(handles: [any RunHandle]) {
        self.handles = LockedValue(handles)
    }

    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        var next: (any RunHandle)?
        handles.mutate { next = $0.removeFirst() }
        return next!
    }
}
