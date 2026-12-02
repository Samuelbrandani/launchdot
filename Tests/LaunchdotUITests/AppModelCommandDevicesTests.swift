import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class AppModelCommandDevicesTests: XCTestCase {
    private let flutterApp = RunProjectOption(
        project: Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha")),
        targets: [Target(name: "dev")]
    )
    private let webApp = RunProjectOption(
        project: Project(name: "site", root: URL(fileURLWithPath: "/tmp/site"), provider: .command),
        targets: [Target(name: "default")]
    )
    private let docsApp = RunProjectOption(
        project: Project(name: "docs", root: URL(fileURLWithPath: "/tmp/docs"), provider: .command),
        targets: [Target(name: "default")]
    )
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let pixel = Device(id: "emulator-5554", name: "Pixel 9", platform: .android, kind: .emulator)

    private func makeModel(
        provider: FakeProvider = FakeProvider(handles: []),
        list: @escaping @MainActor (Project) async throws -> [Device]
    ) -> AppModel {
        AppModel(
            sessions: SessionStore(),
            preferences: PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!),
            projects: [flutterApp, webApp, docsApp],
            devices: [iPhone],
            resolveProvider: { _ in provider },
            listCommandDevices: list
        )
    }

    func testFlutterProjectShowsDaemonDevicesWithoutListing() async throws {
        let calls = LockedValue(0)
        let model = makeModel { _ in
            calls.mutate { $0 += 1 }
            return []
        }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(model.devices.map(\.id), ["sim-1"])
        XCTAssertEqual(calls.value, 0)
    }

    func testCommandProjectListsItsOwnDevicesOncePerSelection() async throws {
        let calls = LockedValue<[String]>([])
        let listed = [pixel]
        let model = makeModel { project in
            calls.mutate { $0.append(project.id) }
            return listed
        }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        XCTAssertEqual(model.selection.deviceID, "emulator-5554")
        model.selectTarget("default")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.value, ["/tmp/site"])
    }

    func testShowingThePickerListsAgain() async throws {
        let calls = LockedValue(0)
        let listed = [pixel]
        let model = makeModel { _ in
            calls.mutate { $0 += 1 }
            return listed
        }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        model.refreshRunDevices()
        try await eventually { calls.value == 2 }
    }

    func testListingInFlightIsNotStartedAgain() async throws {
        let calls = LockedValue(0)
        let gate = ListingGate()
        let listed = [pixel]
        let model = makeModel { _ in
            calls.mutate { $0 += 1 }
            await gate.wait()
            return listed
        }
        model.selectProject("/tmp/site")
        model.refreshRunDevices()
        model.refreshRunDevices()
        try await eventually { calls.value == 1 }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.value, 1)
        gate.open()
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        model.refreshRunDevices()
        try await eventually { calls.value == 2 }
    }

    func testRemovingAProjectDropsItsListingInFlight() async throws {
        let calls = LockedValue(0)
        let gate = ListingGate()
        let listed = [pixel]
        let model = makeModel { _ in
            let call = calls.value
            calls.mutate { $0 += 1 }
            if call == 0 { await gate.wait() }
            return listed
        }
        model.selectProject("/tmp/site")
        try await eventually { calls.value == 1 }
        model.setProjects([flutterApp, docsApp])
        model.setProjects([flutterApp, webApp, docsApp])
        model.selectProject("/tmp/site")
        try await eventually { calls.value == 2 }
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        gate.open()
    }

    func testListingFailureIsClearedOnAFlutterProject() async throws {
        let failure = ProviderRouterError.noCommandConfiguration(projectName: "site")
        let model = makeModel { _ in throw failure }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.commandDeviceFailure == failure.description } }
        model.selectProject("/tmp/alpha")
        XCTAssertNil(model.commandDeviceFailure)
    }

    func testListingFailureBelongsToItsProject() async throws {
        let failure = ProviderRouterError.noCommandConfiguration(projectName: "site")
        let listed = [pixel]
        let model = makeModel { project in
            if project.id == "/tmp/site" { throw failure }
            return listed
        }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.commandDeviceFailure == failure.description } }
        model.selectProject("/tmp/docs")
        XCTAssertNil(model.commandDeviceFailure)
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        XCTAssertNil(model.commandDeviceFailure)
    }

    func testLateFailureFromThePreviousProjectIsNotShown() async throws {
        let failure = ProviderRouterError.noCommandConfiguration(projectName: "site")
        let gate = ListingGate()
        let siteFinished = LockedValue(false)
        let listed = [pixel]
        let model = makeModel { project in
            guard project.id == "/tmp/site" else { return listed }
            await gate.wait()
            siteFinished.mutate { $0 = true }
            throw failure
        }
        model.selectProject("/tmp/site")
        model.selectProject("/tmp/docs")
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        gate.open()
        try await eventually { siteFinished.value }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(model.commandDeviceFailure)
        XCTAssertEqual(model.devices.map(\.id), ["emulator-5554"])
        model.selectProject("/tmp/site")
        XCTAssertEqual(model.commandDeviceFailure, failure.description)
    }

    func testShowingThePickerForAFlutterProjectListsNothing() async throws {
        let calls = LockedValue(0)
        let model = makeModel { _ in
            calls.mutate { $0 += 1 }
            return []
        }
        model.refreshRunDevices()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.value, 0)
    }

    func testGoingBackToAFlutterProjectRestoresDaemonDevices() async throws {
        let listed = [pixel]
        let model = makeModel { _ in listed }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        model.selectProject("/tmp/alpha")
        XCTAssertEqual(model.devices.map(\.id), ["sim-1"])
        XCTAssertEqual(model.selection.deviceID, "sim-1")
    }

    func testRunLastStartsTheFlutterProjectAfterSelectingACommandProject() async throws {
        let listed = [pixel]
        let model = makeModel(provider: FakeProvider(handles: [FakeRunHandle(), FakeRunHandle()])) { _ in listed }
        await model.runSelected()
        let firstID = try XCTUnwrap(model.sessions.sessions.first?.id)
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.devices.map(\.id) == ["emulator-5554"] } }
        XCTAssertEqual(model.lastRun, PillLastRunInfo(projectName: "alpha", targetName: "dev", deviceName: "iPhone 17"))
        await model.runLast()
        XCTAssertEqual(model.sessions.sessions.count, 1)
        XCTAssertNotEqual(model.sessions.sessions.last?.id, firstID)
        XCTAssertEqual(model.sessions.sessions.last?.project.id, "/tmp/alpha")
        XCTAssertEqual(model.sessions.sessions.last?.device.id, "sim-1")
    }

    func testListingFailureIsShownAndBlocksTheRun() async throws {
        let failure = ProviderRouterError.noCommandConfiguration(projectName: "site")
        let model = makeModel { _ in throw failure }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.commandDeviceFailure == failure.description } }
        XCTAssertTrue(model.devices.isEmpty)
        XCTAssertNil(model.resolvedChoice)
    }
}

private final class ListingGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock {
                if isOpen { return true }
                waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let pending = lock.withLock {
            isOpen = true
            let pending = waiters
            waiters = []
            return pending
        }
        pending.forEach { $0.resume() }
    }
}
