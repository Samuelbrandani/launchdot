import LaunchdotCore

public enum MoonPhase: Equatable, Sendable {
    case new
    case waxing(progress: Double?)
    case full
    case blood

    public static func aggregate(_ statuses: [RunStatus]) -> MoonPhase {
        var result = MoonPhase.new
        for status in statuses {
            let candidate = MoonPhase(status)
            if candidate.urgency > result.urgency {
                result = candidate
            }
        }
        return result
    }

    init(_ status: RunStatus) {
        switch status {
        case .starting, .building, .reloading:
            self = .waxing(progress: nil)
        case .running:
            self = .full
        case .stopped:
            self = .new
        case .failed:
            self = .blood
        }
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
