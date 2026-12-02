import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class AppModelTests: XCTestCase {
    private let alpha = RunProjectOption(
        project: Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha")),
        targets: [Target(name: "dev"), Target(name: "prod")]
    )
    private let beta = RunProjectOption(
        project: Project(name: "beta", root: URL(fileURLWithPath: "/tmp/beta")),
        targets: [Target(name: "stage")]
    )
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    private func makeModel(provider: FakeProvider, preferences: PreferencesStore? = nil) -> AppModel {
        let store = preferences ?? PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        return AppModel(
            sessions: SessionStore(),
            preferences: store,
            projects: [alpha, beta],
            devices: [iPhone, chrome],
            makeProvider: { provider }
        )
    }

    func testInitialSelectionPicksTheFirstOptions() {
        let model = makeModel(provider: FakeProvider(handles: []))
        XCTAssertEqual(model.selection, RunSelection(projectID: "/tmp/alpha", targetName: "dev", deviceID: "sim-1"))
        XCTAssertEqual(model.presentation, .rest)
    }

    func testHandleDrivesThePresentation() {
        let model = makeModel(provider: FakeProvider(handles: []))
        model.handle(.pointerEntered)
        XCTAssertEqual(model.presentation, .pill)
        model.handle(.clicked)
        XCTAssertEqual(model.presentation, .panel)
        model.handle(.escapePressed)
        XCTAssertEqual(model.presentation, .rest)
    }

    func testInstallDropOpensThePanelForBuildsOnly() {
        let model = makeModel(provider: FakeProvider(handles: []))
        XCTAssertFalse(model.receiveInstallDrop([URL(fileURLWithPath: "/tmp/notes.txt")]))
        XCTAssertEqual(model.presentation, .rest)
        XCTAssertNil(model.devicePanel.pendingInstall)
        XCTAssertTrue(model.receiveInstallDrop([URL(fileURLWithPath: "/tmp/app.ipa")]))
        XCTAssertEqual(model.presentation, .panel)
        XCTAssertEqual(model.devicePanel.pendingInstall?.displayName, "app.ipa")
    }

    func testRunSelectedStartsASessionAndRemembersIt() async {
        let model = makeModel(provider: FakeProvider(handles: [FakeRunHandle()]))
        await model.runSelected()
        XCTAssertEqual(model.sessions.sessions.count, 1)
        XCTAssertEqual(model.activeSessionID, model.sessions.sessions.first?.id)
        let stored = model.preferences.value(for: CorePreferences.lastSelection)["/tmp/alpha"]
        XCTAssertEqual(stored?.targetName, "dev")
        XCTAssertEqual(stored?.deviceId, "sim-1")
        XCTAssertEqual(model.lastRun, PillLastRunInfo(projectName: "alpha", targetName: "dev", deviceName: "iPhone 17"))
        XCTAssertNil(model.lastErrorMessage)
    }

    func testMoonPhaseFollowsSessionStatus() async throws {
        let handle = FakeRunHandle()
        let model = makeModel(provider: FakeProvider(handles: [handle]))
        XCTAssertEqual(model.moonPhase, .new)
        await model.runSelected()
        XCTAssertEqual(model.moonPhase, .waxing(progress: nil))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { model.moonPhase == .full } }
        handle.emit(.failed("boom"))
        try await eventually { await MainActor.run { model.moonPhase == .blood } }
        XCTAssertEqual(model.pillContent.title, "boom")
    }

    func testActiveSessionFallsBackToTheNewestSession() async {
        let model = makeModel(provider: FakeProvider(handles: [FakeRunHandle(), FakeRunHandle()]))
        await model.runSelected()
        let first = model.sessions.sessions[0]
        model.selectDevice("chrome")
        await model.runSelected()
        let second = model.sessions.sessions[1]
        XCTAssertEqual(model.activeSession?.id, second.id)
        model.activeSessionID = first.id
        XCTAssertEqual(model.activeSession?.id, first.id)
        model.activeSessionID = nil
        XCTAssertEqual(model.activeSession?.id, second.id)
    }

    func testReloadActiveCallsTheHandle() async {
        let handle = FakeRunHandle()
        let model = makeModel(provider: FakeProvider(handles: [handle]))
        await model.runSelected()
        await model.reloadActive()
        XCTAssertEqual(handle.reloadCount.value, 1)
    }

    func testStopActiveStopsTheHandle() async {
        let handle = FakeRunHandle()
        let model = makeModel(provider: FakeProvider(handles: [handle]))
        await model.runSelected()
        await model.stopActive()
        XCTAssertEqual(handle.stopCount.value, 1)
    }

    func testRunLastReusesTheRememberedSelection() async {
        let preferences = PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        let first = makeModel(provider: FakeProvider(handles: [FakeRunHandle()]), preferences: preferences)
        first.selectProject("/tmp/beta")
        first.selectDevice("chrome")
        await first.runSelected()

        let second = makeModel(provider: FakeProvider(handles: [FakeRunHandle()]), preferences: preferences)
        XCTAssertEqual(second.lastRun?.projectName, "beta")
        await second.runLast()
        XCTAssertEqual(second.sessions.sessions.first?.project.name, "beta")
        XCTAssertEqual(second.sessions.sessions.first?.device.id, "chrome")
    }

    func testSelectingAProjectRestoresItsRememberedTarget() async {
        let preferences = PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        let model = makeModel(provider: FakeProvider(handles: [FakeRunHandle()]), preferences: preferences)
        model.selectTarget("prod")
        await model.runSelected()
        model.selectProject("/tmp/beta")
        XCTAssertEqual(model.selection.targetName, "stage")
        model.selectProject("/tmp/alpha")
        XCTAssertEqual(model.selection.targetName, "prod")
    }

    func testSetPlacementPersistsAndNotifies() {
        let model = makeModel(provider: FakeProvider(handles: []))
        let notified = LockedValue<[DisplayPlacement]>([])
        model.onPlacementChange = { placement in notified.mutate { $0.append(placement) } }
        model.setPlacement(.specific(displayUUID: "STUDIO"))
        XCTAssertEqual(model.placement, .specific(displayUUID: "STUDIO"))
        XCTAssertEqual(model.preferences.value(for: DisplayPreferences.placement), .specific(displayUUID: "STUDIO"))
        XCTAssertEqual(notified.value, [.specific(displayUUID: "STUDIO")])
    }

    func testSwitchingBackToSpecificAfterMainSelectsTheMainDisplay() {
        let model = makeModel(provider: FakeProvider(handles: []))
        model.screens = [DisplayResolverTests.builtIn, DisplayResolverTests.studio]
        model.setPlacementMode(.specific)
        XCTAssertEqual(model.placement, .specific(displayUUID: "BUILTIN"))
        model.setPlacement(.specific(displayUUID: "STUDIO"))
        model.setPlacementMode(.main)
        XCTAssertEqual(model.placement, .main)
        model.setPlacementMode(.specific)
        XCTAssertEqual(model.placement, .specific(displayUUID: "BUILTIN"))
    }

    func testSettingProjectsReconcilesTheSelection() {
        let model = makeModel(provider: FakeProvider(handles: []))
        model.setProjects([beta])
        XCTAssertEqual(model.selection.projectID, "/tmp/beta")
        XCTAssertEqual(model.selection.targetName, "stage")
        model.setProjects([])
        XCTAssertNil(model.selection.projectID)
    }
}
