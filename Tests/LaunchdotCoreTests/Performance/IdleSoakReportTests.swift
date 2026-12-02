import XCTest

final class IdleSoakReportTests: XCTestCase {
    func testIdleReportStaysWithinBudgets() throws {
        guard let path = ProcessInfo.processInfo.environment[IdleSoakReportLocation.environmentKey] else {
            throw XCTSkip("Set \(IdleSoakReportLocation.environmentKey) to the report written by Tools/idle-soak.sh")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let report = try JSONDecoder().decode(IdleSoakReport.self, from: data)
        for measurement in try IdleSoakEvaluator.measurements(from: report) {
            PerfGate.check(measurement.metric, measured: measurement.value)
        }
    }
}
