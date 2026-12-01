import XCTest
@testable import LaunchdotCore

final class FlutterRunHandleTests: XCTestCase {
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let project = Project(name: "demo", root: FileManager.default.temporaryDirectory)

    private func provider(extraEnvironment: [String: String] = [:]) throws -> FlutterProvider {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let environment = ProcessInfo.processInfo.environment.merging(extraEnvironment) { _, new in new }
        return FlutterProvider(environment: environment, invocation: ["/bin/bash", script.path])
    }

    private func collect(_ iterator: inout AsyncStream<RunEvent>.Iterator, until stop: (RunEvent) -> Bool) async -> [RunEvent] {
        var collected: [RunEvent] = []
        while let event = await iterator.next() {
            collected.append(event)
            if stop(event) { break }
        }
        return collected
    }

    func testRunReloadAndStop() async throws {
        let handle = try await provider().run(project: project, target: Target(name: "default"), device: device)
        var events = handle.events.makeAsyncIterator()

        let startup = await collect(&events) { if case .started = $0 { return true } else { return false } }
        XCTAssertTrue(startup.contains(.log("Launching lib/main.dart on sim-1 in debug mode...")))
        XCTAssertTrue(startup.contains(.progress("Running Xcode build...")))
        XCTAssertFalse(startup.contains(.progress("Xcode build done.")))
        XCTAssertEqual(startup.last, .started(url: nil))

        let duration = try await handle.hotReload()
        XCTAssertGreaterThan(duration, .zero)

        let restart = try await handle.hotRestart()
        XCTAssertGreaterThan(restart, .zero)

        await handle.stop()
        let shutdown = await collect(&events) { _ in false }
        XCTAssertTrue(shutdown.contains(.log("Reloaded 1 of 812 libraries in 312ms.")))
        XCTAssertTrue(shutdown.contains { if case .reloaded = $0 { return true } else { return false } })
        XCTAssertFalse(shutdown.contains { if case .failed = $0 { return true } else { return false } })
        XCTAssertEqual(shutdown.last, .exited(0))
    }

    func testBuildFailureReportsFailedThenExited() async throws {
        let handle = try await provider(extraEnvironment: ["FAKE_FLUTTER_FAIL": "1"]).run(project: project, target: Target(name: "default"), device: device)
        var iterator = handle.events.makeAsyncIterator()
        let events = await collect(&iterator) { _ in false }
        XCTAssertTrue(events.contains(.log("Error (Xcode): Build failed")))
        XCTAssertTrue(events.contains(.failed("flutter run exited with code 1")))
        XCTAssertEqual(events.last, .exited(1))
    }

    func testReloadBeforeStartThrows() async throws {
        let handle = try await provider(extraEnvironment: ["FAKE_FLUTTER_FAIL": "1"]).run(project: project, target: Target(name: "default"), device: device)
        var iterator = handle.events.makeAsyncIterator()
        _ = await collect(&iterator) { _ in false }
        do {
            _ = try await handle.hotReload()
            XCTFail("Expected hotReload to throw")
        } catch let error as FlutterRunError {
            XCTAssertEqual(error, .notRunning)
        }
    }
}
