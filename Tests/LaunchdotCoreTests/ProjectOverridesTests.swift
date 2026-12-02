import XCTest
@testable import LaunchdotCore

final class ProjectOverridesTests: XCTestCase {
    private func entry(_ name: String, at path: String) -> DetectedProject {
        DetectedProject(project: Project(name: name, root: URL(fileURLWithPath: path)), targets: [], source: .detected)
    }

    func testEmptyOverridesLeaveEntriesUntouched() {
        let entries = [entry("alpha", at: "/ws/alpha"), entry("beta", at: "/ws/beta")]
        XCTAssertEqual(ProjectOverrides.empty.applied(to: entries), entries)
    }

    func testRenameChangesOnlyTheDisplayNameAndKeepsTheID() {
        var overrides = ProjectOverrides.empty
        let alpha = entry("alpha", at: "/ws/alpha")
        overrides.rename(alpha.project, to: "  Shop app ")
        let renamed = overrides.applied(to: [alpha])
        XCTAssertEqual(renamed.map(\.project.name), ["Shop app"])
        XCTAssertEqual(renamed.map(\.id), [alpha.id])
        XCTAssertEqual(renamed.first?.project.root, alpha.project.root)
    }

    func testRenamingToBlankOrTheDetectedNameClearsTheOverride() {
        var overrides = ProjectOverrides.empty
        let alpha = entry("alpha", at: "/ws/alpha")
        overrides.rename(alpha.project, to: "Shop")
        overrides.rename(alpha.project, to: "   ")
        XCTAssertEqual(overrides, .empty)
        overrides.rename(alpha.project, to: "Shop")
        overrides.rename(Project(name: "Shop", root: alpha.project.root), to: "alpha", detectedName: "alpha")
        XCTAssertEqual(overrides, .empty)
    }

    func testHiddenProjectsAreLeftOutAndRememberTheirName() {
        var overrides = ProjectOverrides.empty
        let alpha = entry("alpha", at: "/ws/alpha")
        let beta = entry("beta", at: "/ws/beta")
        overrides.hide(alpha.project)
        XCTAssertEqual(overrides.applied(to: [alpha, beta]).map(\.project.name), ["beta"])
        XCTAssertEqual(overrides.hiddenProjects, [HiddenProject(id: alpha.id, name: "alpha")])
    }

    func testRestoreBringsAHiddenProjectBack() {
        var overrides = ProjectOverrides.empty
        let alpha = entry("alpha", at: "/ws/alpha")
        overrides.hide(alpha.project)
        overrides.restore(projectID: alpha.id)
        XCTAssertEqual(overrides.applied(to: [alpha]), [alpha])
    }

    func testRenamedEntriesAreSortedByTheirNewName() {
        var overrides = ProjectOverrides.empty
        let alpha = entry("alpha", at: "/ws/alpha")
        let beta = entry("beta", at: "/ws/beta")
        overrides.rename(alpha.project, to: "zulu")
        XCTAssertEqual(overrides.applied(to: [alpha, beta]).map(\.project.name), ["beta", "zulu"])
    }

    func testOverridesRoundTripThroughPreferences() throws {
        let suite = "launchdot.tests.overrides.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        var overrides = ProjectOverrides.empty
        overrides.rename(Project(name: "alpha", root: URL(fileURLWithPath: "/ws/alpha")), to: "Shop")
        overrides.hide(Project(name: "beta", root: URL(fileURLWithPath: "/ws/beta")))
        store.set(overrides, for: CorePreferences.projectOverrides)
        XCTAssertEqual(store.value(for: CorePreferences.projectOverrides), overrides)
    }

    func testCatalogPublishesEntriesWithOverridesApplied() async throws {
        let temp = try TempDirectory()
        try temp.makeDirectory("ws")
        try temp.marker("ws/alpha")
        try temp.marker("ws/beta")
        let catalog = ProjectCatalog(
            roots: [temp.path("ws")],
            extraProjects: [],
            detectors: [MarkerDetector()],
            cacheURL: temp.path("cache/catalog.json"),
            scanDepth: 4
        )
        await catalog.scan()
        let entries = await catalog.entries
        let alpha = try XCTUnwrap(entries.first { $0.project.name == "alpha" })
        let beta = try XCTUnwrap(entries.first { $0.project.name == "beta" })
        var overrides = ProjectOverrides.empty
        overrides.rename(alpha.project, to: "Shop")
        overrides.hide(beta.project)

        let stream = await catalog.updates()
        await catalog.setOverrides(overrides)

        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["Shop"])
        var iterator = stream.makeAsyncIterator()
        let published = await iterator.next()
        XCTAssertEqual(published?.map(\.project.name), ["Shop"])
    }

    func testCatalogKeepsOverridesAcrossRescans() async throws {
        let temp = try TempDirectory()
        try temp.makeDirectory("ws")
        try temp.marker("ws/alpha")
        let alphaRoot = temp.path("ws/alpha").canonicalFolder
        var overrides = ProjectOverrides.empty
        overrides.rename(Project(name: "alpha", root: alphaRoot), to: "Shop")
        let catalog = ProjectCatalog(
            roots: [temp.path("ws")],
            extraProjects: [],
            detectors: [MarkerDetector()],
            cacheURL: temp.path("cache/catalog.json"),
            scanDepth: 4,
            overrides: overrides
        )
        await catalog.scan()
        await catalog.scan()
        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["Shop"])
    }
}
