import XCTest
@testable import LaunchdotCore

@MainActor
final class ReloadLatencyPerformanceTests: XCTestCase {
    func testClickToRequestWrittenStaysWithinBudget() async throws {
        try PerfGate.requireOptimizedBuild()
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let project = Project(name: "demo", root: FileManager.default.temporaryDirectory)
        let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
        let store = SessionStore()
        let session = try await store.start(project: project, target: Target(name: "default"), device: device, provider: provider)
        try await eventually { await MainActor.run { session.status == .running } }

        let reloads = 20
        let before = Signposts.statistics(.reloadRequest)
        for _ in 0..<reloads {
            try await store.reload(session)
        }
        let delta = Signposts.statistics(.reloadRequest).subtracting(before)
        XCTAssertEqual(delta.count, reloads)
        PerfGate.check(.reloadRequestMilliseconds, measured: delta.meanNanoseconds / 1_000_000)

        await store.stop(session)
    }
}
