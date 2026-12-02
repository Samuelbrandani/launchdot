import XCTest
@testable import LaunchdotCore

final class ScanInstrumentationTests: XCTestCase {
    func testEnvironmentCaptureIsRecorded() async {
        let before = Signposts.statistics(.environmentCapture)
        _ = try? await ShellEnvironmentCapture.capture(shell: "/bin/sh", timeout: .seconds(10))
        XCTAssertEqual(Signposts.statistics(.environmentCapture).subtracting(before).count, 1)
    }

    func testProjectScanIsRecorded() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchdot-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = ProjectCatalog(
            roots: [root],
            extraProjects: [],
            detectors: [],
            cacheURL: root.appendingPathComponent("cache.json"),
            scanDepth: 2
        )

        let before = Signposts.statistics(.projectScan)
        await catalog.scan()
        XCTAssertEqual(Signposts.statistics(.projectScan).subtracting(before).count, 1)
    }

    func testProcessScanIsRecordedOnceThroughTheContractOverload() {
        let before = Signposts.statistics(.processScan)
        _ = ProcessScanner().scan(includePorts: false)
        XCTAssertEqual(Signposts.statistics(.processScan).subtracting(before).count, 1)
    }

    func testProcessScanWithSessionRootsIsRecorded() {
        let before = Signposts.statistics(.processScan)
        _ = ProcessScanner().scan(includePorts: false, sessionRoots: [UUID(): getpid()])
        XCTAssertEqual(Signposts.statistics(.processScan).subtracting(before).count, 1)
    }
}
