import XCTest
@testable import LaunchdotCore

extension ToolLocator {
    static var fake: ToolLocator {
        ToolLocator(environment: ["PATH": "/fake/bin", "HOME": "/Users/test"], isExecutable: { _ in true }, listDirectory: { _ in [] })
    }
}

final class ToolLocatorTests: XCTestCase {
    func testFixedSystemToolsIgnorePath() {
        let locator = ToolLocator(environment: ["PATH": "/opt/x"], isExecutable: { $0 == "/usr/bin/xcrun" }, listDirectory: { _ in [] })
        XCTAssertEqual(locator.locate(.xcrun)?.path, "/usr/bin/xcrun")
    }

    func testFindsToolOnPath() {
        let locator = ToolLocator(
            environment: ["PATH": "/opt/homebrew/bin:/usr/local/bin"],
            isExecutable: { $0 == "/usr/local/bin/adb" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.adb)?.path, "/usr/local/bin/adb")
    }

    func testFallsBackToAndroidHome() {
        let locator = ToolLocator(
            environment: ["PATH": "/usr/bin", "ANDROID_HOME": "/sdk"],
            isExecutable: { $0 == "/sdk/platform-tools/adb" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.adb)?.path, "/sdk/platform-tools/adb")
    }

    func testFallsBackToDefaultSdkInHome() {
        let locator = ToolLocator(
            environment: ["PATH": "", "HOME": "/Users/dev"],
            isExecutable: { $0 == "/Users/dev/Library/Android/sdk/emulator/emulator" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.emulator)?.path, "/Users/dev/Library/Android/sdk/emulator/emulator")
    }

    func testAvdManagerLivesInCmdlineTools() {
        let locator = ToolLocator(
            environment: ["ANDROID_SDK_ROOT": "/sdk"],
            isExecutable: { $0 == "/sdk/cmdline-tools/latest/bin/avdmanager" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.avdmanager)?.path, "/sdk/cmdline-tools/latest/bin/avdmanager")
    }

    func testAapt2PicksNewestBuildTools() {
        let locator = ToolLocator(
            environment: ["ANDROID_HOME": "/sdk"],
            isExecutable: { $0.hasSuffix("/aapt2") },
            listDirectory: { $0 == "/sdk/build-tools" ? ["33.0.2", "9.0.0", "34.0.0"] : [] }
        )
        XCTAssertEqual(locator.locate(.aapt2)?.path, "/sdk/build-tools/34.0.0/aapt2")
    }

    func testPathWinsOverSdk() {
        let locator = ToolLocator(
            environment: ["PATH": "/usr/local/bin", "ANDROID_HOME": "/sdk"],
            isExecutable: { _ in true },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.adb)?.path, "/usr/local/bin/adb")
    }

    func testMissingToolIsNil() {
        let locator = ToolLocator(environment: ["PATH": "/usr/bin"], isExecutable: { _ in false }, listDirectory: { _ in [] })
        XCTAssertNil(locator.locate(.bundletool))
    }
}
