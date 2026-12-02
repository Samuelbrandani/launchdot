import Foundation

enum PerfMetricID: String, Codable, CaseIterable {
    case logIngestionLinesPerSecond
    case logIngestionEndToEndLinesPerSecond
    case machineParseEventsPerSecond
    case ringBufferAppendsPerSecond
    case ringBufferSnapshotMicroseconds
    case processScanMilliseconds
    case projectScanMilliseconds
    case signpostOverheadMicroseconds
    case reloadRequestMilliseconds
    case launchToDotVisibleMilliseconds
    case idleFootprintMegabytes
    case idleResidentGrowthKilobytes
    case idleCpuMillisecondsPerMinute
    case idleWakeupsPerMinute
    case idleBackgroundIntervals

    var scalesWithRunner: Bool {
        switch self {
        case .logIngestionLinesPerSecond, .logIngestionEndToEndLinesPerSecond, .machineParseEventsPerSecond,
             .ringBufferAppendsPerSecond, .ringBufferSnapshotMicroseconds, .processScanMilliseconds,
             .projectScanMilliseconds, .signpostOverheadMicroseconds, .reloadRequestMilliseconds,
             .launchToDotVisibleMilliseconds:
            return true
        case .idleFootprintMegabytes, .idleResidentGrowthKilobytes, .idleCpuMillisecondsPerMinute,
             .idleWakeupsPerMinute, .idleBackgroundIntervals:
            return false
        }
    }
}

enum PerfDirection: String, Codable {
    case higherIsBetter
    case lowerIsBetter
}

struct PerfBudget: Decodable, Equatable {
    let id: PerfMetricID
    let direction: PerfDirection
    let value: Double
    let unit: String
}

enum PerfBudgetError: Error, Equatable {
    case missingBudget(PerfMetricID)
}

struct PerfVerdict: Encodable, Equatable {
    let metric: PerfMetricID
    let measured: Double
    let budget: Double
    let limit: Double
    let unit: String
    let passed: Bool

    var summary: String {
        let status = passed ? "PASS" : "FAIL"
        return "[perf] \(metric.rawValue) measured=\(Self.format(measured)) \(unit) budget=\(Self.format(budget)) limit=\(Self.format(limit)) \(status)"
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

struct PerfBudgets: Decodable {
    let tolerance: Double
    let metrics: [PerfBudget]

    func budget(for id: PerfMetricID) throws -> PerfBudget {
        guard let found = metrics.first(where: { $0.id == id }) else {
            throw PerfBudgetError.missingBudget(id)
        }
        return found
    }

    func verdict(_ id: PerfMetricID, measured: Double, runnerFactor: Double = 1) throws -> PerfVerdict {
        let found = try budget(for: id)
        let factor = id.scalesWithRunner ? max(runnerFactor, 1) : 1
        let limit: Double
        let passed: Bool
        switch found.direction {
        case .higherIsBetter:
            limit = found.value * (1 - tolerance) / factor
            passed = measured >= limit
        case .lowerIsBetter:
            limit = found.value * (1 + tolerance) * factor
            passed = measured <= limit
        }
        return PerfVerdict(metric: id, measured: measured, budget: found.value, limit: limit, unit: found.unit, passed: passed)
    }
}

extension PerfBudgets {
    static let environmentKey = "LAUNCHDOT_PERF_BUDGETS"
    static let runnerFactorKey = "LAUNCHDOT_PERF_RUNNER_FACTOR"
    private static let repositoryDepthFromSourceFile = 5
    private static let relativePath = "Tools/perf-budgets.json"

    static func url() -> URL {
        if let override = ProcessInfo.processInfo.environment[environmentKey] {
            return URL(fileURLWithPath: override)
        }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<repositoryDepthFromSourceFile {
            root.deleteLastPathComponent()
        }
        return root.appendingPathComponent(relativePath)
    }

    static func runnerFactor(environment: [String: String] = ProcessInfo.processInfo.environment) -> Double {
        guard let raw = environment[runnerFactorKey], let parsed = Double(raw), parsed >= 1 else { return 1 }
        return parsed
    }

    static func load() throws -> PerfBudgets {
        try JSONDecoder().decode(PerfBudgets.self, from: Data(contentsOf: url()))
    }
}
