public enum FlutterDaemonError: Error, Equatable {
    case notRunning
    case startTimedOut
    case processExited
    case requestFailed(String)
    case malformedResponse
}
