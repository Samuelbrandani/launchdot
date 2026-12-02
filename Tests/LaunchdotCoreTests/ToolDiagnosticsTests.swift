import XCTest
@testable import LaunchdotCore

private struct FakeFiles: FileChecking {
    let executables: Set<String>

    func isExecutableFile(atPath path: String) -> Bool {
        executables.contains(path)
    }
}

final class ToolDiagnosticsTests: XCTestCase {
    private func report(_ tool: Tool, in reports: [ToolReport]) -> ToolReport? {
        reports.first { $0.tool == tool }
    }

    func testFindsToolOnPath() {
        let files = FakeFiles(executables: ["/opt/homebrew/bin/flutter"])
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/usr/bin:/opt/homebrew/bin"], files: files)
        XCTAssertEqual(report(.flutter, in: reports)?.resolvedPath, "/opt/homebrew/bin/flutter")
        XCTAssertEqual(report(.flutter, in: reports)?.isAvailable, true)
        XCTAssertEqual(report(.flutter, in: reports)?.disabledFeatures, [])
    }

    func testReportsMissingToolWithDisabledFeatures() {
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/usr/bin"], files: FakeFiles(executables: []))
        let bundletool = report(.bundletool, in: reports)
        XCTAssertNil(bundletool?.resolvedPath)
        XCTAssertEqual(bundletool?.isAvailable, false)
        XCTAssertEqual(bundletool?.disabledFeatures, [.aabInstall])
        XCTAssertEqual(report(.adb, in: reports)?.disabledFeatures, [.androidDeviceActions, .androidInstall])
        XCTAssertEqual(report(.flutter, in: reports)?.disabledFeatures, [.runFlutterProjects, .flutterDevices])
    }

    func testFindsAndroidToolsUnderSDKRoot() {
        let files = FakeFiles(executables: [
            "/sdk/platform-tools/adb",
            "/sdk/emulator/emulator",
            "/sdk/cmdline-tools/latest/bin/avdmanager"
        ])
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/usr/bin", "ANDROID_HOME": "/sdk"], files: files)
        XCTAssertEqual(report(.adb, in: reports)?.resolvedPath, "/sdk/platform-tools/adb")
        XCTAssertEqual(report(.emulator, in: reports)?.resolvedPath, "/sdk/emulator/emulator")
        XCTAssertEqual(report(.avdmanager, in: reports)?.resolvedPath, "/sdk/cmdline-tools/latest/bin/avdmanager")
    }

    func testFirstPathEntryWins() {
        let files = FakeFiles(executables: ["/a/fvm", "/b/fvm"])
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/a:/b"], files: files)
        XCTAssertEqual(report(.fvm, in: reports)?.resolvedPath, "/a/fvm")
    }

    func testXcrunFallsBackToSystemLocation() {
        let files = FakeFiles(executables: ["/usr/bin/xcrun"])
        let reports = ToolDiagnostics.evaluate(environment: [:], files: files)
        XCTAssertEqual(report(.xcrun, in: reports)?.resolvedPath, "/usr/bin/xcrun")
    }

    func testAllToolsCoveredInDeclaredOrder() {
        let reports = ToolDiagnostics.evaluate(environment: [:], files: FakeFiles(executables: []))
        XCTAssertEqual(reports.map(\.tool), [.flutter, .fvm, .adb, .emulator, .avdmanager, .xcrun, .bundletool])
    }

    func testDisabledFeaturesAggregatesUniqueInOrder() {
        let reports = ToolDiagnostics.evaluate(environment: [:], files: FakeFiles(executables: ["/usr/bin/xcrun"]))
        let disabled = ToolDiagnostics.disabledFeatures(in: reports)
        XCTAssertEqual(disabled, [
            .runFlutterProjects,
            .flutterDevices,
            .fvmPinnedSDK,
            .androidDeviceActions,
            .androidInstall,
            .androidEmulatorBoot,
            .androidEmulatorManagement,
            .aabInstall,
        ])
    }

    func testFileManagerCheckerRejectsDirectoriesAndNonExecutables() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = root.appendingPathComponent("flutter", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let plain = root.appendingPathComponent("plain")
        try Data().write(to: plain)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plain.path)

        let executable = root.appendingPathComponent("tool")
        try Data().write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let checker = FileManagerChecker()
        XCTAssertFalse(checker.isExecutableFile(atPath: directory.path))
        XCTAssertFalse(checker.isExecutableFile(atPath: plain.path))
        XCTAssertTrue(checker.isExecutableFile(atPath: executable.path))
        XCTAssertFalse(checker.isExecutableFile(atPath: root.appendingPathComponent("missing").path))
    }
}
