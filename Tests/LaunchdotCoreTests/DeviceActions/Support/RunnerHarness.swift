import Foundation
@testable import LaunchdotCore

struct RunnerHarness {
    static let fixedDate: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 14, minute: 30, second: 5))!
    }()

    let runner: ScriptedCommandRunner
    let actions: DeviceActionRunner
    let outputDirectory: URL

    init(startedEarlyExit: Int32? = nil, responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) {
        outputDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-actions-\(UUID().uuidString)", isDirectory: true)
        runner = ScriptedCommandRunner(startedEarlyExit: startedEarlyExit, responder)
        actions = DeviceActionRunner(
            simctl: SimctlClient(environment: [:], runner: runner, locator: .fake),
            adb: AdbClient(environment: [:], runner: runner, locator: .fake),
            avd: AvdManagerClient(environment: [:], runner: runner, locator: .fake),
            outputDirectory: outputDirectory,
            now: { RunnerHarness.fixedDate },
            timeZone: TimeZone(identifier: "UTC")!
        )
    }

    func file(_ name: String) -> URL {
        outputDirectory.appendingPathComponent(name)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: outputDirectory)
    }
}
