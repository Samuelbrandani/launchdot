import Foundation
@testable import LaunchdotCore

struct IdleSoakSample: Decodable, Equatable {
    let elapsedSeconds: Int
    let residentKilobytes: Int
    let cpuMilliseconds: Int
}

struct IdleSoakReport: Decodable {
    let settleSeconds: Int
    let durationSeconds: Int
    let afterSettle: TelemetrySnapshot
    let afterCalibration: TelemetrySnapshot
    let afterIdle: TelemetrySnapshot
    let samples: [IdleSoakSample]
}

struct PerfMeasurement: Equatable {
    let metric: PerfMetricID
    let value: Double
}

enum IdleSoakEvaluatorError: Error, Equatable {
    case tooFewSamples(Int)
    case launchNotRecorded(Int)
    case emptyWindow
}

enum IdleSoakReportLocation {
    static let environmentKey = "LAUNCHDOT_IDLE_REPORT"
}

enum IdleSoakEvaluator {
    private static let backgroundIntervals: [SignpostName] = [.logBatch, .processScan, .projectScan, .environmentCapture]
    private static let bytesPerMegabyte = 1_048_576.0
    private static let nanosecondsPerMillisecond = 1_000_000.0
    private static let secondsPerMinute = 60.0

    static func measurements(from report: IdleSoakReport) throws -> [PerfMeasurement] {
        guard report.samples.count >= 2, let first = report.samples.first, let last = report.samples.last else {
            throw IdleSoakEvaluatorError.tooFewSamples(report.samples.count)
        }
        let launch = report.afterIdle.statistics(for: .launch)
        guard launch.count == 1 else {
            throw IdleSoakEvaluatorError.launchNotRecorded(launch.count)
        }
        let windowSeconds = Double(last.elapsedSeconds - first.elapsedSeconds)
        guard windowSeconds > 0 else {
            throw IdleSoakEvaluatorError.emptyWindow
        }
        let minutes = windowSeconds / secondsPerMinute

        let requestOverhead = difference(report.afterCalibration.interruptWakeups, report.afterSettle.interruptWakeups)
        let idleWakeups = max(0, difference(report.afterIdle.interruptWakeups, report.afterCalibration.interruptWakeups) - requestOverhead)
        let background = backgroundIntervals.reduce(0) { total, name in
            total + report.afterIdle.statistics(for: name).count - report.afterSettle.statistics(for: name).count
        }
        let largestFootprint = [report.afterSettle, report.afterCalibration, report.afterIdle].map(\.footprintBytes).max() ?? 0

        return [
            PerfMeasurement(metric: .launchToDotVisibleMilliseconds, value: Double(launch.maxNanoseconds) / nanosecondsPerMillisecond),
            PerfMeasurement(metric: .idleFootprintMegabytes, value: Double(largestFootprint) / bytesPerMegabyte),
            PerfMeasurement(metric: .idleResidentGrowthKilobytes, value: Double(max(0, last.residentKilobytes - first.residentKilobytes))),
            PerfMeasurement(metric: .idleCpuMillisecondsPerMinute, value: Double(max(0, last.cpuMilliseconds - first.cpuMilliseconds)) / minutes),
            PerfMeasurement(metric: .idleWakeupsPerMinute, value: Double(idleWakeups) / minutes),
            PerfMeasurement(metric: .idleBackgroundIntervals, value: Double(max(0, background)))
        ]
    }

    private static func difference(_ later: UInt64, _ earlier: UInt64) -> Int {
        Int(later) - Int(earlier)
    }
}
