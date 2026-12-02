import XCTest
@testable import LaunchdotCore

final class AppConnectorTests: XCTestCase {
    private final class ScriptedTransport: ControlTransport, @unchecked Sendable {
        private let outcomes: LockedValue<[Result<ControlResponse, Error>]>
        let calls = LockedValue(0)

        init(_ outcomes: [Result<ControlResponse, Error>]) {
            self.outcomes = LockedValue(outcomes)
        }

        func send(_ request: ControlRequest) async throws -> ControlResponse {
            calls.mutate { $0 += 1 }
            var next: Result<ControlResponse, Error>?
            outcomes.mutate { next = $0.isEmpty ? nil : $0.removeFirst() }
            return try (next ?? .failure(ControlClientError.appNotRunning)).get()
        }
    }

    private final class CountingLauncher: AppLaunching, @unchecked Sendable {
        let launches = LockedValue(0)
        private let failure: Error?

        init(failure: Error? = nil) {
            self.failure = failure
        }

        func launch() throws {
            launches.mutate { $0 += 1 }
            if let failure { throw failure }
        }
    }

    private let notRunning: Result<ControlResponse, Error> = .failure(ControlClientError.appNotRunning)
    private let success: Result<ControlResponse, Error> = .success(.sessions([]))
    private let tinyDelays: [Duration] = [.milliseconds(1), .milliseconds(1), .milliseconds(1)]

    func testSendsDirectlyWhenTheAppIsRunning() async throws {
        let transport = ScriptedTransport([success])
        let launcher = CountingLauncher()
        let response = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
        XCTAssertEqual(response, .sessions([]))
        XCTAssertEqual(launcher.launches.value, 0)
        XCTAssertEqual(transport.calls.value, 1)
    }

    func testLaunchesTheAppAndRetriesUntilTheSocketAppears() async throws {
        let transport = ScriptedTransport([notRunning, notRunning, notRunning, success])
        let launcher = CountingLauncher()
        let response = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
        XCTAssertEqual(response, .sessions([]))
        XCTAssertEqual(launcher.launches.value, 1)
        XCTAssertEqual(transport.calls.value, 4)
    }

    func testGivesUpAfterTheRetryBudget() async {
        let transport = ScriptedTransport([])
        let launcher = CountingLauncher()
        let connector = AppConnector(transport: transport, launcher: launcher, retryDelays: [.milliseconds(1), .milliseconds(1)])
        do {
            _ = try await connector.send(.listSessions)
            XCTFail("Expected appDidNotStart")
        } catch {
            XCTAssertEqual(error as? AppConnectorError, .appDidNotStart)
        }
        XCTAssertEqual(transport.calls.value, 3)
    }

    func testOtherErrorsAreNotRetried() async {
        let transport = ScriptedTransport([.failure(ControlClientError.malformedResponse)])
        let launcher = CountingLauncher()
        do {
            _ = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
            XCTFail("Expected malformedResponse")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .malformedResponse)
        }
        XCTAssertEqual(launcher.launches.value, 0)
    }

    func testLauncherFailureIsPropagated() async {
        let transport = ScriptedTransport([notRunning])
        let launcher = CountingLauncher(failure: AppConnectorError.appNotInstalled("x"))
        do {
            _ = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
            XCTFail("Expected appNotInstalled")
        } catch {
            XCTAssertEqual(error as? AppConnectorError, .appNotInstalled("x"))
        }
    }

    func testOpenCommandArguments() {
        XCTAssertEqual(OpenCommandLauncher.arguments(bundleIdentifier: "com.example.app"), ["-g", "-b", "com.example.app"])
    }
}
