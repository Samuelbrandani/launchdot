import XCTest
@testable import LaunchdotCore

final class ProcessClassifierTests: XCTestCase {
    private func kind(_ path: String, _ arguments: [String]) -> ManagedProcessKind {
        ProcessClassifier.kind(for: ProcessCommandLine(executablePath: path, arguments: arguments))
    }

    func testFlutterRunThroughLauncherScript() {
        XCTAssertEqual(kind("/bin/bash", ["/bin/bash", "/opt/flutter/bin/flutter", "run", "--machine", "-d", "ios"]), .flutterRun)
    }

    func testFlutterRunThroughFvm() {
        XCTAssertEqual(kind("/usr/local/bin/fvm", ["fvm", "flutter", "run", "--machine"]), .flutterRun)
    }

    func testFlutterRunWithLeadingOption() {
        XCTAssertEqual(kind("/bin/bash", ["bash", "/opt/flutter/bin/flutter", "-v", "run"]), .flutterRun)
    }

    func testFlutterBuildIsNotRun() {
        XCTAssertEqual(kind("/bin/bash", ["bash", "/opt/flutter/bin/flutter", "build", "apk"]), .other)
    }

    func testFlutterRunAfterLauncherExecsTheDartVM() {
        let arguments = ["dart", "--packages=/x/.packages", "/opt/flutter/bin/cache/flutter_tools.snapshot", "run", "--machine", "-d", "ios"]
        XCTAssertEqual(kind("/opt/flutter/bin/cache/dart-sdk/bin/dart", arguments), .flutterRun)
    }

    func testFlutterRunSubcommandAfterToolOptions() {
        let arguments = ["dart", "/opt/flutter/bin/cache/flutter_tools.snapshot", "-v", "run"]
        XCTAssertEqual(kind("/opt/flutter/bin/cache/dart-sdk/bin/dart", arguments), .flutterRun)
    }

    func testOtherFlutterToolsSubcommandsAreFlutterTools() {
        let dart = "/opt/flutter/bin/cache/dart-sdk/bin/dart"
        let snapshot = "/opt/flutter/bin/cache/flutter_tools.snapshot"
        XCTAssertEqual(kind(dart, ["dart", snapshot, "daemon"]), .flutterTools)
        XCTAssertEqual(kind(dart, ["dart", snapshot, "build", "apk"]), .flutterTools)
        XCTAssertEqual(kind(dart, ["dart", snapshot]), .flutterTools)
    }

    func testPlainDart() {
        XCTAssertEqual(kind("/opt/dart/bin/dart", ["dart", "run", "build_runner", "watch"]), .dart)
    }

    func testDartAnalysisServerIsExcluded() {
        XCTAssertEqual(kind("/opt/dart/bin/dart", ["dart", "language-server", "--client-id", "x"]), .other)
        XCTAssertEqual(kind("/opt/dart/bin/dart", ["dart", "/x/analysis_server.dart.snapshot", "--lsp"]), .other)
    }

    func testDartDevToolsIsExcluded() {
        XCTAssertEqual(kind("/opt/dart/bin/dart", ["dart", "devtools", "--port", "9100"]), .other)
    }

    func testAndroidEmulator() {
        XCTAssertEqual(kind("/Users/me/Library/Android/sdk/emulator/qemu/darwin-aarch64/qemu-system-aarch64", ["qemu-system-aarch64", "-avd", "Pixel_8"]), .androidEmulator)
    }

    func testIosSimulatorAppAndRuntime() {
        XCTAssertEqual(kind("/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator", ["Simulator"]), .iosSimulator)
        XCTAssertEqual(kind("/Library/Developer/CoreSimulator/Volumes/iOS/RuntimeRoot/sbin/launchd_sim", ["launchd_sim", "/x"]), .iosSimulator)
    }

    func testUnrelatedProcess() {
        XCTAssertEqual(kind("/usr/bin/ssh", ["ssh", "host"]), .other)
    }

    func testPathOnlyCommandLineStillClassifiesByExecutableName() {
        XCTAssertEqual(kind("/opt/dart/bin/dart", []), .dart)
        XCTAssertEqual(kind("", ["qemu-system-x86_64"]), .androidEmulator)
    }

    func testCandidateNames() {
        for name in ["dart", "flutter", "fvm", "bash", "sh", "Simulator", "launchd_sim", "qemu-system-aarch64"] {
            XCTAssertTrue(ProcessClassifier.isCandidate(name: name), name)
        }
        for name in ["Safari", "zsh", "node", "java", "dartaotruntime"] {
            XCTAssertFalse(ProcessClassifier.isCandidate(name: name), name)
        }
    }
}
