public enum LogLineSeverity: Equatable, Sendable {
    case normal
    case error
}

public enum LogLineClassifier {
    private enum ErrorMarker: String, CaseIterable {
        case error
        case exception
        case failed
        case fatal
        case androidFlutterError = "e/flutter"
    }

    public static func severity(of line: String) -> LogLineSeverity {
        let lowered = line.lowercased()
        return ErrorMarker.allCases.contains { lowered.contains($0.rawValue) } ? .error : .normal
    }
}
