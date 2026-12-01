import XCTest
@testable import LaunchdotCore

enum FakeDaemonMode: String {
    case normal
    case neverConnect = "never-connect"
    case exitEarly = "exit-early"
    case crash
}

enum FakeDaemonVariant: String {
    case alternate = "alt"
}

struct FakeDaemonFixture {
    let sdk: FlutterSDK
    let alternateSDK: FlutterSDK
    let environment: [String: String]
    let logURL: URL

    init(mode: FakeDaemonMode = .normal, crashes: Int = 0, failEnableAt: Int = 0) throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-daemon", withExtension: "sh", subdirectory: "Fixtures"))
        let invocation = ["/bin/bash", script.path]
        logURL = FileManager.default.temporaryDirectory.appendingPathComponent("fake-daemon-\(UUID().uuidString).log")
        sdk = FlutterSDK(invocation: invocation, workingDirectory: FileManager.default.temporaryDirectory)
        alternateSDK = FlutterSDK(
            invocation: ["FAKE_DAEMON_VARIANT=\(FakeDaemonVariant.alternate.rawValue)"] + invocation,
            workingDirectory: URL(fileURLWithPath: "/tmp")
        )
        environment = ProcessInfo.processInfo.environment.merging([
            "FAKE_DAEMON_LOG": logURL.path,
            "FAKE_DAEMON_MODE": mode.rawValue,
            "FAKE_DAEMON_CRASHES": String(crashes),
            "FAKE_DAEMON_FAIL_ENABLE_AT": String(failEnableAt)
        ]) { _, new in new }
    }

    var logLines: [String] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    var startCount: Int {
        logLines.filter { $0 == "start daemon" }.count
    }
}
