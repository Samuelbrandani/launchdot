import XCTest
@testable import LaunchdotCore

final class ProjectScannerTests: XCTestCase {
    private let scanner = ProjectScanner(detectors: [MarkerDetector()])

    private func names(_ results: [FolderResult]) -> [String] {
        results.flatMap(\.projects).map(\.project.name).sorted()
    }

    func testFindsProjectsAtDifferentDepths() async throws {
        let temp = try TempDirectory()
        try temp.marker("a")
        try temp.marker("group/b")
        try temp.marker("group/deeper/c")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["a", "b", "c"])
    }

    func testRootItselfCanBeAProject() async throws {
        let temp = try TempDirectory()
        try temp.write(MarkerDetector.markerFileName)
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(results.map(\.folder.path), [temp.url.path])
    }

    func testRespectsDepthLimit() async throws {
        let temp = try TempDirectory()
        try temp.marker("l1/l2/l3/l4")
        try temp.marker("l1/l2/l3/l4x/l5")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["l4"])
    }

    func testSkipsHeavyFoldersAndHiddenFolders() async throws {
        let temp = try TempDirectory()
        try temp.marker("keep")
        for skipped in ["node_modules/x", "build/x", ".dart_tool/x", "Pods/x", ".git/x", ".hidden/x", "keep2/node_modules/x"] {
            try temp.marker(skipped)
        }
        try temp.marker("keep2")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["keep", "keep2"])
    }

    func testDoesNotDescendIntoProjects() async throws {
        let temp = try TempDirectory()
        try temp.marker("outer")
        try temp.marker("outer/example")
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(names(results), ["outer"])
    }

    func testDoesNotFollowSymbolicLinks() async throws {
        let outside = try TempDirectory()
        try outside.marker("real")
        let temp = try TempDirectory()
        try temp.makeSymbolicLink("link", to: outside.url)
        try temp.makeSymbolicLink("direct", to: outside.path("real"))

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 0)
    }

    func testFolderWithConfigIsAProjectEvenWithoutADetectorMatch() async throws {
        let temp = try TempDirectory()
        try temp.write("tool/\(ConfigLoader.fileName)", "provider: command\nrun: make\n")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].projects.first?.source, .file)
        XCTAssertEqual(results[0].projects.first?.project.provider, .command)
    }

    func testMultiProjectConfigYieldsOneResultWithSeveralProjects() async throws {
        let temp = try TempDirectory()
        try temp.write("mono/\(ConfigLoader.fileName)", "projects:\n  - name: one\n  - name: two\n    cwd: sub\n")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].projects.map(\.project.name), ["one", "two"])
    }

    func testBrokenConfigIsReportedAsFailure() async throws {
        let temp = try TempDirectory()
        try temp.write("broken/\(ConfigLoader.fileName)", "targets: [")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results[0].projects.isEmpty)
        XCTAssertEqual(results[0].failure?.folder.path, temp.path("broken").path)
        XCTAssertFalse(results[0].failure?.message.isEmpty ?? true)
    }

    func testMissingRootYieldsNothing() async throws {
        let temp = try TempDirectory()
        let results = await scanner.scan(root: temp.path("does-not-exist"), maxDepth: 4)
        XCTAssertEqual(results.count, 0)
    }

    func testDetectsFlutterProjectsThroughFlutterProvider() async throws {
        let temp = try TempDirectory()
        try temp.flutterProject("apps/real")
        try temp.write("apps/dart_only/pubspec.yaml", TempDirectory.dartOnlyPubspec)
        let flutterScanner = ProjectScanner(detectors: [FlutterProvider(environment: [:])])

        let results = await flutterScanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["real"])
    }
}
