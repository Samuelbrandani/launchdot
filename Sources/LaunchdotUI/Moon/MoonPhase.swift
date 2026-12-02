import LaunchdotCore

public struct MoonPhaseSample: Equatable, Sendable {
    public let status: RunStatus
    public let progress: Double?

    public init(status: RunStatus, progress: Double?) {
        self.status = status
        self.progress = progress
    }
}

public enum MoonPhase: Equatable, Sendable {
    case new
    case waxing(progress: Double?)
    case full
    case blood

    public static func aggregate(_ statuses: [RunStatus]) -> MoonPhase {
        aggregate(samples: statuses.map { MoonPhaseSample(status: $0, progress: nil) })
    }

    public static func aggregate(samples: [MoonPhaseSample]) -> MoonPhase {
        var result = MoonPhase.new
        for sample in samples {
            let candidate = MoonPhase(sample)
            if candidate.urgency > result.urgency {
                result = candidate
            } else if case .waxing(let current) = result, case .waxing(let incoming) = candidate {
                result = .waxing(progress: merged(current, incoming))
            }
        }
        return result
    }

    init(_ sample: MoonPhaseSample) {
        switch sample.status {
        case .building:
            self = .waxing(progress: sample.progress)
        case .starting, .reloading:
            self = .waxing(progress: nil)
        case .running:
            self = .full
        case .stopped:
            self = .new
        case .failed:
            self = .blood
        }
    }

    private static func merged(_ current: Double?, _ incoming: Double?) -> Double? {
        guard let current, let incoming else { return nil }
        return min(current, incoming)
    }

    private var urgency: Int {
        switch self {
        case .new: return 0
        case .full: return 1
        case .waxing: return 2
        case .blood: return 3
        }
    }
}
