import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
private final class FakeUpdateController: UpdateControlling {
    var canCheckForUpdates = true
    var automaticallyChecksForUpdates = false
    private(set) var checks = 0

    func checkForUpdates() {
        checks += 1
    }
}

@MainActor
final class SettingsUpdatesTests: XCTestCase {
    private func makeDependencies() -> SettingsDependencies {
        let preferences = PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        let model = AppModel(
            sessions: SessionStore(),
            preferences: preferences,
            projects: [],
            devices: [],
            makeProvider: { FakeProvider(handles: []) }
        )
        let commands = AppCommands(model: model)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return SettingsDependencies(
            model: model,
            commands: commands,
            hotkeys: HotkeyManager(model: model, commands: commands),
            catalog: {
                ProjectCatalog(
                    roots: [],
                    extraProjects: [],
                    detectors: [],
                    cacheURL: temp.appendingPathComponent("projects.json"),
                    scanDepth: 1
                )
            },
            environment: EnvironmentStore(
                cacheURL: temp.appendingPathComponent("environment.json"),
                home: temp,
                shell: "/bin/zsh"
            ),
            scanConfigurationChanged: {}
        )
    }

    func testUpdatesControllerIsAbsentByDefault() {
        XCTAssertNil(makeDependencies().updates)
    }

    func testUpdatesControllerIsCarriedToTheSettingsWindow() {
        let controller = FakeUpdateController()
        var dependencies = makeDependencies()
        dependencies.updates = controller
        dependencies.updates?.automaticallyChecksForUpdates = true
        dependencies.updates?.checkForUpdates()
        XCTAssertTrue(controller.automaticallyChecksForUpdates)
        XCTAssertEqual(controller.checks, 1)
    }

    func testBetaExplanationSaysStableReleasesAreStillOffered() {
        XCTAssertTrue(UpdateChannel.beta.explanation.contains("stable releases are still offered"))
    }
}
