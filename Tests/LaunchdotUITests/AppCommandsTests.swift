import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class AppCommandsTests: XCTestCase {
    private static let simulator = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    private func makePreferences() -> PreferencesStore {
        PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
    }

    private func makeModel(
        provider: FakeProvider,
        projects: [RunProjectOption],
        devices: [Device] = [simulator],
        preferences: PreferencesStore? = nil
    ) -> AppModel {
        AppModel(
            sessions: SessionStore(),
            preferences: preferences ?? makePreferences(),
            projects: projects,
            devices: devices,
            makeProvider: { provider }
        )
    }

    private let alpha = RunProjectOption(
        project: Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha")),
        targets: [Target(name: "dev")]
    )

    func testRunLastIsDisabledWithoutAHandlerOrAnythingToRun() {
        let empty = AppCommands(model: makeModel(provider: FakeProvider(handles: []), projects: []))
        empty.runLastHandler = {}
        XCTAssertFalse(empty.canRunLast)

        let commands = AppCommands(model: makeModel(provider: FakeProvider(handles: []), projects: [alpha]))
        XCTAssertFalse(commands.canRunLast)
        commands.runLastHandler = {}
        XCTAssertTrue(commands.canRunLast)
    }

    func testRunLastIsDisabledWhenTheStoredDeviceIsMissingAndNothingResolves() {
        let preferences = makePreferences()
        preferences.set(Optional(alpha.id), for: DotPreferences.lastProjectID)
        preferences.set([alpha.id: LastSelection(targetName: "dev", deviceId: "gone")], for: CorePreferences.lastSelection)
        let model = makeModel(provider: FakeProvider(handles: []), projects: [alpha], devices: [], preferences: preferences)
        let commands = AppCommands(model: model)
        commands.runLastHandler = {}
        XCTAssertNotNil(model.lastRun)
        XCTAssertFalse(model.canRunLast)
        XCTAssertFalse(commands.canRunLast)
    }

    func testReloadIsDisabledOnceTheActiveSessionStops() async throws {
        let handle = FakeRunHandle()
        let model = makeModel(provider: FakeProvider(handles: [handle]), projects: [alpha])
        let commands = AppCommands(model: model)
        XCTAssertFalse(commands.canReloadActive)
        await model.runSelected()
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { commands.canReloadActive } }
        handle.emit(.failed("boom"))
        try await eventually { await MainActor.run { !commands.canReloadActive } }
        XCTAssertNotNil(commands.activeSession)
    }
}
