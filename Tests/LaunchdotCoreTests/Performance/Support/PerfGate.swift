import XCTest

enum PerfGate {
    static let reportKey = "LAUNCHDOT_PERF_REPORT"
    private static let recorded = LockedValue<[PerfVerdict]>([])

    static func requireOptimizedBuild() throws {
        #if DEBUG
        throw XCTSkip("Performance tests run in release: swift test -c release -Xswiftc -enable-testing --filter PerformanceTests")
        #endif
    }

    static func check(_ metric: PerfMetricID, measured: Double, file: StaticString = #filePath, line: UInt = #line) {
        do {
            let verdict = try PerfBudgets.load().verdict(metric, measured: measured, runnerFactor: PerfBudgets.runnerFactor())
            print(verdict.summary)
            record(verdict)
            if !verdict.passed {
                XCTFail(verdict.summary, file: file, line: line)
            }
        } catch {
            XCTFail("Budget lookup failed for \(metric.rawValue): \(error)", file: file, line: line)
        }
    }

    private static func record(_ verdict: PerfVerdict) {
        recorded.mutate { $0.append(verdict) }
        guard let path = ProcessInfo.processInfo.environment[reportKey] else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(recorded.value) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
