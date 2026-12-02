import XCTest
@testable import LaunchdotCore

final class ProjectScanPerformanceTests: XCTestCase {
    func testScanOfTenThousandFoldersStaysWithinBudget() async throws {
        try PerfGate.requireOptimizedBuild()
        let scratch = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("launchdot-perf-\(UUID().uuidString)", isDirectory: true)
        let root = scratch.appendingPathComponent("tree", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try GeneratedProjectTree.make(at: root)

        var samples: [Double] = []
        for iteration in 0..<4 {
            let catalog = ProjectCatalog(
                roots: [root],
                extraProjects: [],
                detectors: [MarkerFileDetector()],
                cacheURL: scratch.appendingPathComponent("cache-\(iteration).json"),
                scanDepth: 4
            )
            let startedAt = ContinuousClock.now
            await catalog.scan()
            let elapsed = startedAt.duration(to: .now).seconds
            let found = await catalog.entries.count
            XCTAssertEqual(found, GeneratedProjectTree.projectCount)
            if iteration > 0 {
                samples.append(elapsed)
            }
        }
        PerfGate.check(.projectScanMilliseconds, measured: PerfMeasure.median(samples) * 1_000)
    }
}
