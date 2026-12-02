import LaunchdotCore
import XCTest
@testable import LaunchdotUI

@MainActor
final class ProjectsSettingsModelTests: XCTestCase {
    private let alpha = DetectedProject(project: Project(name: "alpha", root: URL(fileURLWithPath: "/ws/alpha")), targets: [], source: .detected)

    private func makeModel() -> (ProjectsSettingsModel, PreferencesStore, ProjectCatalog) {
        let preferences = PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-catalog-\(UUID().uuidString).json")
        let catalog = ProjectCatalog(roots: [], extraProjects: [], detectors: [], cacheURL: cache, scanDepth: 1)
        return (ProjectsSettingsModel(catalog: { catalog }, preferences: preferences), preferences, catalog)
    }

    func testRenameStoresTheNameAndMarksTheProjectRenamed() async {
        let (model, preferences, _) = makeModel()
        await model.rename(alpha, to: "Shop")
        XCTAssertTrue(preferences.value(for: CorePreferences.projectOverrides).isRenamed(projectID: alpha.id))
        XCTAssertTrue(model.isRenamed(alpha))
    }

    func testResetNameDropsTheStoredName() async {
        let (model, preferences, _) = makeModel()
        await model.rename(alpha, to: "Shop")
        await model.resetName(alpha)
        XCTAssertEqual(preferences.value(for: CorePreferences.projectOverrides), .empty)
        XCTAssertFalse(model.isRenamed(alpha))
    }

    func testHideListsTheProjectAsHiddenAndRestoreBringsItBack() async {
        let (model, preferences, _) = makeModel()
        await model.hide(alpha)
        XCTAssertEqual(model.hiddenProjects, [HiddenProject(id: alpha.id, name: "alpha")])
        await model.restore(HiddenProject(id: alpha.id, name: "alpha"))
        XCTAssertEqual(model.hiddenProjects, [])
        XCTAssertEqual(preferences.value(for: CorePreferences.projectOverrides), .empty)
    }
}
