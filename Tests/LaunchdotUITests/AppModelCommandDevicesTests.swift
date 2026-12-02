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
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let pixel = Device(id: "emulator-5554", name: "Pixel 9", platform: .android, kind: .emulator)

    private func makeModel(list: @escaping @MainActor (Project) async throws -> [Device]) -> AppModel {
        AppModel(
            sessions: SessionStore(),
            preferences: PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!),
            projects: [flutterApp, webApp],
            devices: [iPhone],
            resolveProvider: { _ in FakeProvider(handles: []) },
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
        try await eventually { calls.value == 1 }
        model.refreshRunDevices()
        try await eventually { calls.value == 2 }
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

    func testListingFailureIsShownAndBlocksTheRun() async throws {
        let failure = ProviderRouterError.noCommandConfiguration(projectName: "site")
        let model = makeModel { _ in throw failure }
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.commandDeviceFailure == failure.description } }
        XCTAssertTrue(model.devices.isEmpty)
        XCTAssertNil(model.resolvedChoice)
    }
}
