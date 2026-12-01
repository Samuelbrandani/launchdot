import XCTest
@testable import LaunchdotCore

final class FlutterSDKTests: XCTestCase {
    private func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-sdk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func installFlutter(version: String, in home: URL) throws -> URL {
        let bin = home.appendingPathComponent("fvm/versions/\(version)/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let executable = bin.appendingPathComponent("flutter")
        FileManager.default.createFile(atPath: executable.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        return executable
    }

    private func makeProject(named name: String, in home: URL, fvmrc: String?, workingDirectory: String? = nil) throws -> Project {
        let root = home.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let fvmrc {
            try Data(fvmrc.utf8).write(to: root.appendingPathComponent(".fvmrc"))
        }
        if let workingDirectory {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(workingDirectory), withIntermediateDirectories: true)
        }
        return Project(name: name, root: root, workingDirectory: workingDirectory, usesFVM: fvmrc != nil)
    }

    func testNonFVMProjectsShareOneSDK() throws {
        let home = try makeHome()
        let first = try makeProject(named: "a", in: home, fvmrc: nil)
        let second = try makeProject(named: "b", in: home, fvmrc: nil)
        XCTAssertEqual(FlutterSDK(project: first, home: home), FlutterSDK(project: second, home: home))
        XCTAssertEqual(FlutterSDK(project: first, home: home).invocation, ["flutter"])
        XCTAssertEqual(FlutterSDK(project: first, home: home).workingDirectory, home)
    }

    func testFVMProjectPinnedToInstalledVersionUsesThatExecutable() throws {
        let home = try makeHome()
        let executable = try installFlutter(version: "3.38.7", in: home)
        let project = try makeProject(named: "isa", in: home, fvmrc: #"{"flutter":"3.38.7"}"#)
        let sdk = FlutterSDK(project: project, home: home)
        XCTAssertEqual(sdk.invocation, [executable.path])
        XCTAssertEqual(sdk.workingDirectory, home)
    }

    func testTwoFVMProjectsPinnedToSameVersionShareOneSDK() throws {
        let home = try makeHome()
        _ = try installFlutter(version: "3.38.7", in: home)
        let first = try makeProject(named: "one", in: home, fvmrc: #"{"flutter":"3.38.7"}"#)
        let second = try makeProject(named: "two", in: home, fvmrc: #"{"flutter":"3.38.7"}"#)
        XCTAssertEqual(FlutterSDK(project: first, home: home), FlutterSDK(project: second, home: home))
    }

    func testFVMProjectWithoutInstalledVersionFallsBackToFvmCommand() throws {
        let home = try makeHome()
        let project = try makeProject(named: "isa", in: home, fvmrc: #"{"flutter":"9.9.9"}"#)
        let sdk = FlutterSDK(project: project, home: home)
        XCTAssertEqual(sdk.invocation, ["fvm", "flutter"])
        XCTAssertEqual(sdk.workingDirectory, project.runDirectory)
    }

    func testFvmrcIsFoundAbovePackageDirectory() throws {
        let home = try makeHome()
        let executable = try installFlutter(version: "3.38.7", in: home)
        let project = try makeProject(named: "isa", in: home, fvmrc: #"{"flutter":"3.38.7"}"#, workingDirectory: "packages/app")
        XCTAssertEqual(FlutterSDK(project: project, home: home).invocation, [executable.path])
    }

    func testVersionContainingPathSeparatorIsRejected() throws {
        let home = try makeHome()
        _ = try installFlutter(version: "3.38.7", in: home)
        let project = try makeProject(named: "evil", in: home, fvmrc: #"{"flutter":"../../../bin"}"#)
        XCTAssertEqual(FlutterSDK(project: project, home: home).invocation, ["fvm", "flutter"])
    }
}
