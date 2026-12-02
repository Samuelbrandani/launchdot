import XCTest
@testable import LaunchdotCore

@MainActor
final class SignpostInstrumentationTests: XCTestCase {
    private static let reloadRequestCeilingNanoseconds: Double = 250_000_000

    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let project = Project(name: "demo", root: FileManager.default.temporaryDirectory)

    func testReloadRecordsRequestRoundTripAndLogBatchIntervals() async throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let store = SessionStore()
        let session = try await store.start(project: project, target: Target(name: "default"), device: device, provider: provider)
        try await eventually { await MainActor.run { session.status == .running } }

        let requestBefore = Signposts.statistics(.reloadRequest)
        let roundTripBefore = Signposts.statistics(.reloadRoundTrip)
        let batchBefore = Signposts.statistics(.logBatch)

        try await store.reload(session)

        XCTAssertEqual(Signposts.statistics(.reloadRequest).subtracting(requestBefore).count, 1)
        XCTAssertEqual(Signposts.statistics(.reloadRoundTrip).subtracting(roundTripBefore).count, 1)
        XCTAssertLessThan(Signposts.statistics(.reloadRequest).subtracting(requestBefore).meanNanoseconds, Self.reloadRequestCeilingNanoseconds)
        try await eventually { Signposts.statistics(.logBatch).subtracting(batchBefore).count > 0 }

        await store.stop(session)
    }

    func testRestartRecordsRequestInterval() async throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let store = SessionStore()
        let session = try await store.start(project: project, target: Target(name: "default"), device: device, provider: provider)
        try await eventually { await MainActor.run { session.status == .running } }

        let before = Signposts.statistics(.reloadRequest)
        try await store.restart(session)
        XCTAssertEqual(Signposts.statistics(.reloadRequest).subtracting(before).count, 1)

        await store.stop(session)
    }

    func testReloadWithoutTraceDoesNotRecordRequestInterval() async throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let handle = try await provider.run(project: project, target: Target(name: "default"), device: device)
        var events = handle.events.makeAsyncIterator()
        while let event = await events.next() {
            if case .started = event { break }
        }

        let before = Signposts.statistics(.reloadRequest)
        _ = try await handle.hotReload()
        XCTAssertEqual(Signposts.statistics(.reloadRequest).subtracting(before).count, 0)

        await handle.stop()
    }
}
