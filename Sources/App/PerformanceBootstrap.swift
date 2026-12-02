import LaunchdotCore

@MainActor
enum PerformanceBootstrap {
    private static var reporter: TelemetryReporter?

    static func beginLaunch() {
        LaunchTrace.begin()
    }

    static func installTelemetry() {
        reporter = TelemetryReporter.fromEnvironment()
        reporter?.start()
    }
}
