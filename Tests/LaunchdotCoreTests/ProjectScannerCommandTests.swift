import XCTest
@testable import LaunchdotCore

final class ProjectScannerCommandTests: XCTestCase {
    private static let viteManifest = #"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#
    private let scanner = ProjectScanner(detectors: ProviderRouter.detectors)

    private func found(_ results: [FolderResult]) -> [String: ProviderKind] {
        Dictionary(uniqueKeysWithValues: results.flatMap(\.projects).map { ($0.project.root.path, $0.project.provider) })
    }

    func testFlutterAppNestedUnderAViteRootIsListed() async throws {
        let temp = try TempDirectory()
        try temp.write("package.json", Self.viteManifest)
        let app = try temp.flutterProject("app")
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(found(results), [temp.url.path: .command, app.path: .flutter])
    }

    func testCommandPackagesNestedUnderAViteRootAreNotListed() async throws {
        let temp = try TempDirectory()
        try temp.write("package.json", Self.viteManifest)
        try temp.write("packages/ui/package.json", Self.viteManifest)
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(found(results), [temp.url.path: .command])
    }

    func testDescentUnderAViteRootKeepsTheDepthLimit() async throws {
        let temp = try TempDirectory()
        try temp.write("package.json", Self.viteManifest)
        let reachable = try temp.flutterProject("l1/l2/l3/l4")
        _ = try temp.flutterProject("l1/l2/l3/l4x/l5")
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(found(results), [temp.url.path: .command, reachable.path: .flutter])
    }

    func testDescentUnderAViteRootSkipsHeavyFolders() async throws {
        let temp = try TempDirectory()
        try temp.write("package.json", Self.viteManifest)
        _ = try temp.flutterProject("node_modules/plugin/example")
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(found(results), [temp.url.path: .command])
    }

    func testFlutterAndConfigFoldersAreStillNotDescended() async throws {
        let temp = try TempDirectory()
        let outer = try temp.flutterProject("outer")
        _ = try temp.flutterProject("outer/example")
        try temp.write("tool/\(ConfigLoader.fileName)", "provider: command\nrun: make\n")
        _ = try temp.flutterProject("tool/app")
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(found(results), [outer.path: .flutter, temp.path("tool").path: .command])
    }
}
