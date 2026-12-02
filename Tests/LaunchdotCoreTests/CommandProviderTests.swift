import XCTest
@testable import LaunchdotCore

final class CommandProviderTests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment
    private let project = Project(name: "demo", root: FileManager.default.temporaryDirectory, provider: .command)
    private let localDevice = Device(id: "sim-1", name: "Local", platform: .ios, kind: .simulator)

    private func fakeCommand(_ mode: String, arguments: String = "") throws -> String {
        let script = try CommandFixtures.url("fake-interactive.sh")
        return "/bin/bash \(ShellQuoting.quote(script.path)) \(mode) \(arguments)"
    }

    private func collect(_ iterator: inout AsyncStream<RunEvent>.Iterator, until stop: (RunEvent) -> Bool) async -> [RunEvent] {
        var collected: [RunEvent] = []
        while let event = await iterator.next() {
            collected.append(event)
            if stop(event) { break }
        }
        return collected
    }

    private func isStarted(_ event: RunEvent) -> Bool {
        if case .started = event { return true }
        return false
    }

    private func logs(_ events: [RunEvent]) -> [String] {
        events.compactMap { if case .log(let line) = $0 { return line } else { return nil } }
    }

    func testRunFlipsToRunningOnReadyThenReloadsRestartsAndStopsThroughKeys() async throws {
        let config = CommandProviderConfig(
            run: try fakeCommand("expo", arguments: "{device} {port}"),
            keys: CommandKeys(reload: "r", restart: "R", stop: "^C"),
            ready: "Logs for your project will appear below"
        )
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        var events = handle.events.makeAsyncIterator()

        let startup = await collect(&events) { isStarted($0) }
        XCTAssertEqual(startup.first, .progress("Running \(try fakeCommand("expo", arguments: "sim-1 5173"))"))
        XCTAssertTrue(logs(startup).contains("args: sim-1 5173"))
        XCTAssertTrue(logs(startup).contains("Logs for your project will appear below. Press Ctrl+C to exit."))
        XCTAssertEqual(startup.last, .started(url: nil))

        let reload = try await handle.hotReload()
        XCTAssertEqual(reload, .zero)
        let afterReload = await collect(&events) { $0 == .log("key:r") }
        XCTAssertTrue(afterReload.contains(.reloaded(.zero)))

        let restart = try await handle.hotRestart()
        XCTAssertEqual(restart, .zero)
        _ = await collect(&events) { $0 == .log("key:R") }

        await handle.stop()
        let shutdown = await collect(&events) { _ in false }
        XCTAssertTrue(shutdown.contains(.log("key:ctrl-c")))
        XCTAssertFalse(shutdown.contains { if case .failed = $0 { return true } else { return false } })
        XCTAssertEqual(shutdown.last, .exited(0))
    }

    func testVitePresetCapturesWebUrlFromColoredOutput() async throws {
        let config = CommandProviderConfig(preset: .vite, run: try fakeCommand("vite"))
        let device = Device(id: "browser", name: "Browser", platform: .web, kind: .browser)
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: device)
        var events = handle.events.makeAsyncIterator()
        let startup = await collect(&events) { isStarted($0) }
        XCTAssertTrue(logs(startup).contains("  ➜  Local:   http://localhost:5173/"))
        XCTAssertEqual(startup.last, .started(url: URL(string: "http://localhost:5173/")))
        await handle.stop()
        _ = await collect(&events) { _ in false }
    }

    func testReloadBeforeReadyThrowsNotReady() async throws {
        let config = CommandProviderConfig(
            run: try fakeCommand("silent"),
            keys: CommandKeys(reload: "r"),
            ready: "this never appears"
        )
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        do {
            _ = try await handle.hotReload()
            XCTFail("Expected hotReload to throw")
        } catch let error as CommandRunError {
            XCTAssertEqual(error, .notReady)
        }
        await handle.stop()
    }

    func testMissingKeyThrowsKeyNotConfigured() async throws {
        let config = CommandProviderConfig(run: try fakeCommand("expo"))
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        var events = handle.events.makeAsyncIterator()
        _ = await collect(&events) { isStarted($0) }
        do {
            _ = try await handle.hotRestart()
            XCTFail("Expected hotRestart to throw")
        } catch let error as CommandRunError {
            XCTAssertEqual(error, .keyNotConfigured(.restart))
        }
        await handle.stop()
    }

    func testNonZeroExitBeforeStopReportsFailure() async throws {
        let config = CommandProviderConfig(run: "echo boom; exit 4")
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        var events = handle.events.makeAsyncIterator()
        let all = await collect(&events) { _ in false }
        XCTAssertTrue(all.contains(.log("boom")))
        XCTAssertTrue(all.contains(.failed("Command exited with code 4")))
        XCTAssertEqual(all.last, .exited(4))
        do {
            _ = try await handle.hotReload()
            XCTFail("Expected hotReload to throw")
        } catch let error as CommandRunError {
            XCTAssertEqual(error, .notRunning)
        }
    }

    func testRunWithoutCommandForPlatformThrows() async {
        let provider = CommandProvider(config: CommandProviderConfig(preset: .expo), environment: environment)
        let browser = Device(id: "browser", name: "Browser", platform: .web, kind: .browser)
        do {
            _ = try await provider.run(project: project, target: Target(name: "default"), device: browser)
            XCTFail("Expected run to throw")
        } catch let error as CommandProviderError {
            XCTAssertEqual(error, .noRunCommand(.web))
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }
}
