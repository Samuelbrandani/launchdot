public enum SignpostName: String, CaseIterable, Codable, Sendable {
    case launch
    case hoverToPill
    case reloadRequest
    case reloadRoundTrip
    case logBatch
    case processScan
    case projectScan
    case environmentCapture
}

public enum SignpostSubsystem {
    public static let identifier = "com.samuelbrandani.launchdot"
    public static let category = "Performance"
}

extension SignpostName {
    var staticName: StaticString {
        switch self {
        case .launch: return "launch"
        case .hoverToPill: return "hoverToPill"
        case .reloadRequest: return "reloadRequest"
        case .reloadRoundTrip: return "reloadRoundTrip"
        case .logBatch: return "logBatch"
        case .processScan: return "processScan"
        case .projectScan: return "projectScan"
        case .environmentCapture: return "environmentCapture"
        }
    }
}
