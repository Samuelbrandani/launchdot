import Foundation

public struct DeviceToolbox: Sendable {
    public let simctl: SimctlClient
    public let adb: AdbClient
    public let avd: AvdManagerClient
    public let recordings: RecordingRegistry
    private let locator: ToolLocator

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil, recordings: RecordingRegistry = RecordingRegistry()) {
        let sharedRunner = runner ?? ProcessCommandRunner(environment: environment)
        let sharedLocator = locator ?? ToolLocator(environment: environment)
        simctl = SimctlClient(environment: environment, runner: sharedRunner, locator: sharedLocator)
        adb = AdbClient(environment: environment, runner: sharedRunner, locator: sharedLocator)
        avd = AvdManagerClient(environment: environment, runner: sharedRunner, locator: sharedLocator)
        self.recordings = recordings
        self.locator = sharedLocator
    }

    public var isBundletoolAvailable: Bool {
        locator.locate(.bundletool) != nil
    }

    public func actionRunner(outputDirectory: URL) -> DeviceActionRunner {
        DeviceActionRunner(simctl: simctl, adb: adb, avd: avd, outputDirectory: outputDirectory, recordings: recordings)
    }
}
