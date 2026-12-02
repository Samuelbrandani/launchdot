import XCTest
@testable import LaunchdotCore

final class CLIInstallerTests: XCTestCase {
    private func makeInstaller(withHelper: Bool = true) throws -> (installer: CLIInstaller, helper: URL, binDirectory: URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ld-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let helper = base.appendingPathComponent("Helpers/launchdot")
        if withHelper {
            try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: helper.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        }
        let bin = base.appendingPathComponent("home/.local/bin", isDirectory: true)
        return (CLIInstaller(helperURL: helper, installDirectory: bin), helper, bin)
    }

    func testInstallCreatesTheDirectoryAndSymlink() throws {
        let (installer, helper, _) = try makeInstaller()
        XCTAssertEqual(installer.status(), .notInstalled)
        let link = try installer.install()
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), helper.path)
        XCTAssertEqual(installer.status(), .installed)
    }

    func testInstallReplacesAnExistingSymlink() throws {
        let (installer, helper, bin) = try makeInstaller()
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: installer.linkURL, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        XCTAssertEqual(installer.status(), .pointsElsewhere(URL(fileURLWithPath: "/usr/bin/true")))
        try installer.install()
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: installer.linkURL.path), helper.path)
    }

    func testInstallRefusesToOverwriteARegularFile() throws {
        let (installer, _, bin) = try makeInstaller()
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: installer.linkURL.path, contents: Data("mine".utf8))
        XCTAssertEqual(installer.status(), .blockedByFile)
        XCTAssertThrowsError(try installer.install()) {
            XCTAssertEqual($0 as? CLIInstallError, .blockedByExistingFile(installer.linkURL))
        }
        XCTAssertEqual(try String(contentsOf: installer.linkURL, encoding: .utf8), "mine")
    }

    func testInstallFailsWithoutTheHelper() throws {
        let (installer, helper, _) = try makeInstaller(withHelper: false)
        XCTAssertFalse(installer.isHelperAvailable)
        XCTAssertThrowsError(try installer.install()) {
            XCTAssertEqual($0 as? CLIInstallError, .helperMissing(helper))
        }
    }

    func testUninstallRemovesOnlyItsOwnLink() throws {
        let (installer, _, _) = try makeInstaller()
        try installer.install()
        try installer.uninstall()
        XCTAssertEqual(installer.status(), .notInstalled)

        try FileManager.default.createSymbolicLink(at: installer.linkURL, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        try installer.uninstall()
        XCTAssertEqual(installer.status(), .pointsElsewhere(URL(fileURLWithPath: "/usr/bin/true")))
    }

    func testPathDetection() throws {
        let (installer, _, bin) = try makeInstaller()
        XCTAssertTrue(installer.isInstallDirectoryOnPath("/usr/bin:\(bin.path):/bin"))
        XCTAssertTrue(installer.isInstallDirectoryOnPath("\(bin.path)/"))
        XCTAssertFalse(installer.isInstallDirectoryOnPath("/usr/bin:/bin"))
        XCTAssertFalse(installer.isInstallDirectoryOnPath(""))
    }
}
