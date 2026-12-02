import XCTest
@testable import LaunchdotCore

final class LogIngestionPerformanceTests: XCTestCase {
    func testPipelineThroughputStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let chunks = SyntheticFlutterOutput.chunks(totalLines: PerfWorkload.logLines)
        var totalLines = 0
        var retainedLines = 0
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            var pipeline = IngestionPipeline()
            for chunk in chunks {
                pipeline.consume(chunk)
            }
            pipeline.finish()
            totalLines = pipeline.totalLines
            retainedLines = pipeline.retainedLines
        }
        XCTAssertEqual(totalLines, PerfWorkload.logLines)
        XCTAssertEqual(retainedLines, PerfWorkload.historyCapacity)
        PerfGate.check(.logIngestionLinesPerSecond, measured: Double(PerfWorkload.logLines) / seconds)
    }

    func testEndToEndThroughputThroughFlutterRunHandleStaysWithinBudget() async throws {
        try PerfGate.requireOptimizedBuild()
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter-flood", withExtension: "sh", subdirectory: "Fixtures"))
        let environment = ProcessInfo.processInfo.environment.merging(
            [PerfWorkload.floodLinesKey: String(PerfWorkload.logLines)]
        ) { _, new in new }
        let provider = FlutterProvider(environment: environment, invocation: ["/bin/bash", script.path])
        let project = Project(name: "flood", root: FileManager.default.temporaryDirectory)
        let device = Device(id: "flood-device", name: "Flood", platform: .ios, kind: .simulator)

        var samples: [Double] = []
        for iteration in 0..<4 {
            let startedAt = ContinuousClock.now
            let handle = try await provider.run(project: project, target: Target(name: "default"), device: device)
            var logged = 0
            for await event in handle.events {
                if case .log = event {
                    logged += 1
                }
            }
            let elapsed = startedAt.duration(to: .now).seconds
            XCTAssertEqual(logged, PerfWorkload.logLines)
            if iteration > 0 {
                samples.append(elapsed)
            }
        }
        PerfGate.check(.logIngestionEndToEndLinesPerSecond, measured: Double(PerfWorkload.logLines) / PerfMeasure.median(samples))
    }
}
