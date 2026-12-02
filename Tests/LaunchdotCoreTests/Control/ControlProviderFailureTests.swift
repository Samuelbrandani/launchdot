import XCTest
@testable import LaunchdotCore

@MainActor
final class ControlProviderFailureTests: XCTestCase {
    func testRouterErrorReachesTheCaller() async {
        let known = ControlHarness.project
        let device = ControlHarness.iPhone
        let failure = ProviderRouterError.noCommandConfiguration(projectName: known.project.name)
        let sources = ControlSources(
            projects: { [known] },
            devices: { [device] },
            provider: { _ in throw failure },
            lastSelection: { _ in nil },
            rememberSelection: { _, _, _ in },
            activeSessionID: { nil },
            supports: { _, _ in false },
            perform: { _, _ in .done }
        )
        let store = SessionStore()
        let handler = LiveControlHandler(sessions: store, sources: sources)
        let response = await handler.handle(.run(RunParameters(workingDirectory: known.project.root.path)))
        guard case .failure(let error) = response else {
            return XCTFail("Expected a failure, got \(response)")
        }
        XCTAssertEqual(error.code, .actionFailed)
        XCTAssertEqual(error.message, failure.description)
        XCTAssertTrue(store.sessions.isEmpty)
    }
}
