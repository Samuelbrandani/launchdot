import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class AppModelProviderTests: XCTestCase {
    private let flutterApp = RunProjectOption(
        project: Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha")),
        targets: [Target(name: "dev")]
    )
    private let webApp = RunProjectOption(
        project: Project(name: "site", root: URL(fileURLWithPath: "/tmp/site"), provider: .command),
        targets: [Target(name: "default")]
    )
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    private func makeModel(resolveProvider: @escaping @MainActor (Project) async throws -> any Provider) -> AppModel {
        let listed = [iPhone]
        return AppModel(
            sessions: SessionStore(),
            preferences: PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!),
            projects: [flutterApp, webApp],
            devices: [iPhone],
            resolveProvider: resolveProvider,
            listCommandDevices: { _ in listed }
        )
    }

    private func selectSite(in model: AppModel) async throws {
        model.selectProject("/tmp/site")
        try await eventually { await MainActor.run { model.resolvedChoice?.project.id == "/tmp/site" } }
    }

    func testRunSelectedResolvesTheProviderForTheSelectedProject() async throws {
        let asked = LockedValue<[String]>([])
        let provider = FakeProvider(handles: [FakeRunHandle()])
        let model = makeModel { project in
            asked.mutate { $0.append(project.id) }
            return provider
        }
        try await selectSite(in: model)
        await model.runSelected()
        XCTAssertEqual(asked.value, ["/tmp/site"])
        XCTAssertEqual(model.sessions.sessions.first?.project.provider, .command)
        XCTAssertNil(model.lastErrorMessage)
    }

    func testAFailedResolutionStartsNoSessionAndShowsTheReason() async throws {
        let failure = ProviderRouterError.noCommandConfiguration(projectName: "site")
        let model = makeModel { _ in throw failure }
        try await selectSite(in: model)
        await model.runSelected()
        XCTAssertTrue(model.sessions.sessions.isEmpty)
        XCTAssertNil(model.activeSessionID)
        XCTAssertEqual(model.lastErrorMessage, failure.description)
    }
}
