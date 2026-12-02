import XCTest
@testable import LaunchdotCore

final class WatchChangePlannerTests: XCTestCase {
    private let roots = [URL(fileURLWithPath: "/r")]

    private func plan(_ changes: [ChangeEvent], known: Set<String> = [], maxDepth: Int = 4) -> [PlannedRescan] {
        WatchChangePlanner.plan(changes: changes, roots: roots, knownProjectFolders: known, maxDepth: maxDepth)
    }

    private func file(_ path: String) -> ChangeEvent { ChangeEvent(path: path, isDirectory: false) }
    private func directory(_ path: String) -> ChangeEvent { ChangeEvent(path: path, isDirectory: true) }
    private func mustScan(_ path: String) -> ChangeEvent { ChangeEvent(path: path, isDirectory: false, mustScanSubtree: true) }

    func testMustScanOnNonProjectFolderRescansThatSubtree() {
        XCTAssertEqual(
            plan([mustScan("/r/group/cloned")]),
            [PlannedRescan(folder: URL(fileURLWithPath: "/r/group/cloned"), remainingDepth: 2)]
        )
    }

    func testMustScanInsideKnownProjectRescansTheProject() {
        XCTAssertEqual(
            plan([mustScan("/r/app/lib/src")], known: ["/r/app"]),
            [PlannedRescan(folder: URL(fileURLWithPath: "/r/app"), remainingDepth: 3)]
        )
    }

    func testMustScanOnRootRescansTheWholeRoot() {
        XCTAssertEqual(plan([mustScan("/r")]), [PlannedRescan(folder: URL(fileURLWithPath: "/r"), remainingDepth: 4)])
    }

    func testMustScanOnAncestorOfRootRescansTheRoot() {
        XCTAssertEqual(plan([mustScan("/")]), [PlannedRescan(folder: URL(fileURLWithPath: "/r"), remainingDepth: 4)])
    }

    func testMustScanOnUnrelatedPathOrIgnoredFolderIsIgnored() {
        XCTAssertEqual(plan([mustScan("/elsewhere"), mustScan("/r/node_modules/x"), mustScan("/r/.git")]), [])
    }

    func testMarkerFileInsideKnownProjectRescansTheProjectFolder() {
        let plans = plan([file("/r/app/pubspec.yaml")], known: ["/r/app"])
        XCTAssertEqual(plans, [PlannedRescan(folder: URL(fileURLWithPath: "/r/app"), remainingDepth: 3)])
    }

    func testPackageManifestInsideKnownDetectedCommandFolderRescansThatFolder() {
        let plans = plan([file("/r/web/package.json")], known: ["/r/web"])
        XCTAssertEqual(plans, [PlannedRescan(folder: URL(fileURLWithPath: "/r/web"), remainingDepth: 3)])
    }

    func testPackageManifestInNewFolderRescansThatFolder() {
        XCTAssertEqual(plan([file("/r/site/package.json")]).map(\.folder.path), ["/r/site"])
    }

    func testNestedGradleFileAndEntryFileRescanTheOwningProject() {
        let plans = plan(
            [file("/r/app/android/app/build.gradle.kts"), file("/r/app/lib/main_dev.dart")],
            known: ["/r/app"]
        )
        XCTAssertEqual(plans.map(\.folder.path), ["/r/app"])
    }

    func testOrdinaryFileInsideKnownProjectIsIgnored() {
        XCTAssertEqual(plan([file("/r/app/lib/src/widget.dart"), file("/r/app/README.md")], known: ["/r/app"]), [])
    }

    func testDirectoryInsideKnownProjectIsIgnoredButTheProjectFolderItselfCounts() {
        XCTAssertEqual(plan([directory("/r/app/lib/src")], known: ["/r/app"]), [])
        XCTAssertEqual(plan([directory("/r/app")], known: ["/r/app"]).map(\.folder.path), ["/r/app"])
    }

    func testNewDirectoryOutsideProjectsIsRescannedWithRemainingDepth() {
        XCTAssertEqual(
            plan([directory("/r/group/new")]),
            [PlannedRescan(folder: URL(fileURLWithPath: "/r/group/new"), remainingDepth: 2)]
        )
    }

    func testNewMarkerFileOutsideProjectsRescansItsParent() {
        XCTAssertEqual(
            plan([file("/r/fresh/pubspec.yaml")]),
            [PlannedRescan(folder: URL(fileURLWithPath: "/r/fresh"), remainingDepth: 3)]
        )
    }

    func testLaunchdotConfigAndFvmrcAreRelevantDespiteBeingHidden() {
        XCTAssertEqual(plan([file("/r/a/.launchdot.yml"), file("/r/b/.fvmrc")]).map(\.folder.path), ["/r/a", "/r/b"])
    }

    func testSkippedAndHiddenFoldersAreIgnored() {
        let changes = [
            file("/r/app/node_modules/x/pubspec.yaml"),
            directory("/r/build"),
            file("/r/app/.dart_tool/pubspec.yaml"),
            file("/r/.git/HEAD"),
            directory("/r/.cache/thing"),
            file("/r/Pods/pubspec.yaml")
        ]
        XCTAssertEqual(plan(changes), [])
    }

    func testPathsOutsideRootsAreIgnored() {
        XCTAssertEqual(plan([directory("/elsewhere/x"), directory("/rx/y")]), [])
    }

    func testBeyondDepthBudgetIsIgnored() {
        XCTAssertEqual(plan([directory("/r/a/b/c/d/e")]), [])
        XCTAssertEqual(plan([directory("/r/a/b/c/d")]).map(\.remainingDepth), [0])
    }

    func testPlansInsideAnotherPlanCollapseIntoTheAncestor() {
        let plans = plan([directory("/r/a/b"), directory("/r/a"), directory("/r/c/d")])
        XCTAssertEqual(plans.map(\.folder.path), ["/r/a", "/r/c/d"])
    }

    func testDuplicatesCollapse() {
        let plans = plan([file("/r/app/pubspec.yaml"), file("/r/app/pubspec.yaml")], known: ["/r/app"])
        XCTAssertEqual(plans.count, 1)
    }

    func testMostSpecificRootWinsWhenRootsNest() {
        let nested = [URL(fileURLWithPath: "/r"), URL(fileURLWithPath: "/r/inner")]
        let plans = WatchChangePlanner.plan(
            changes: [directory("/r/inner/x")],
            roots: nested,
            knownProjectFolders: [],
            maxDepth: 4
        )
        XCTAssertEqual(plans, [PlannedRescan(folder: URL(fileURLWithPath: "/r/inner/x"), remainingDepth: 3)])
    }
}
