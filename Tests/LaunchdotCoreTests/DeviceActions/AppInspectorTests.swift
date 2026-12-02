import XCTest
@testable import LaunchdotCore

final class AppInspectorTests: XCTestCase {
    private func invoker(_ runner: ScriptedCommandRunner) -> ToolInvoker {
        ToolInvoker(runner: runner, locator: .fake)
    }

    private func artifact(_ path: String) throws -> AppArtifact {
        try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: path)))
    }

    func testAppBundleIdentifierIsReadFromInfoPlist() async throws {
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent("Runner-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundle) }
        try Fixture.data("Info.plist.xml").write(to: bundle.appendingPathComponent("Info.plist"))
        let inspector = AppInspector(invoker: invoker(ScriptedCommandRunner()))
        let identifier = try await inspector.identifier(of: try XCTUnwrap(AppArtifact(url: bundle)))
        XCTAssertEqual(identifier, "com.isalab.atende.dev")
    }

    func testAppWithoutInfoPlistThrows() async throws {
        let inspector = AppInspector(invoker: invoker(ScriptedCommandRunner()))
        do {
            _ = try await inspector.identifier(of: try artifact("/nonexistent/Runner.app"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("Info.plist"))
        }
    }

    private func ipaRunner(listing: String, plist: Data) -> ScriptedCommandRunner {
        ScriptedCommandRunner { invocation in
            invocation.arguments.first == "-Z1" ? .success(listing) : .success(data: plist)
        }
    }

    func testIpaIdentifierComesFromUnzippedPlist() async throws {
        let plist = try Fixture.data("Info.plist.xml")
        let listing = """
        Payload/
        Payload/Runner.app/
        Payload/Runner.app/Watch/Companion.app/Info.plist
        Payload/Runner.app/Info.plist
        Payload/Runner.app/PlugIns/Share.appex/Info.plist
        """
        let runner = ipaRunner(listing: listing, plist: plist)
        let identifier = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/App.ipa"))
        XCTAssertEqual(identifier, "com.isalab.atende.dev")
        XCTAssertEqual(runner.commandLines, [
            "unzip -Z1 /tmp/App.ipa",
            "unzip -p /tmp/App.ipa Payload/Runner.app/Info.plist"
        ])
    }

    func testIpaEntryWithWildcardCharactersIsEscaped() async throws {
        let plist = try Fixture.data("Info.plist.xml")
        let runner = ipaRunner(listing: "Payload/Runner[dev].app/Info.plist\n", plist: plist)
        _ = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/App.ipa"))
        XCTAssertEqual(runner.invocations.value.last?.arguments, ["-p", "/tmp/App.ipa", "Payload/Runner\\[dev].app/Info.plist"])
    }

    func testIpaWithoutTopLevelAppInfoPlistThrows() async throws {
        let runner = ipaRunner(listing: "Payload/Runner.app/Watch/Companion.app/Info.plist\n", plist: Data())
        do {
            _ = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/App.ipa"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("Info.plist"))
        }
        XCTAssertEqual(runner.commandLines, ["unzip -Z1 /tmp/App.ipa"])
    }

    func testApkPackageNameComesFromAapt2() async throws {
        let runner = ScriptedCommandRunner { _ in .success("com.isalab.atende\n") }
        let identifier = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/app.apk"))
        XCTAssertEqual(identifier, "com.isalab.atende")
        XCTAssertEqual(runner.commandLines, ["aapt2 dump packagename /tmp/app.apk"])
    }

    func testAabPackageNameComesFromBundletool() async throws {
        let runner = ScriptedCommandRunner { _ in .success("com.isalab.atende\n") }
        let identifier = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/app.aab"))
        XCTAssertEqual(identifier, "com.isalab.atende")
        XCTAssertEqual(runner.commandLines, ["bundletool dump manifest --bundle=/tmp/app.aab --xpath=/manifest/@package"])
    }

    func testEmptyPackageNameThrows() async throws {
        let runner = ScriptedCommandRunner { _ in .success("\n") }
        do {
            _ = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/app.apk"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("package name"))
        }
    }

    func testBundletoolInstallBuildsThenInstallsAndPassesAdb() async throws {
        let runner = ScriptedCommandRunner()
        let directory = FileManager.default.temporaryDirectory
        try await BundletoolClient(invoker: invoker(runner)).install(bundle: URL(fileURLWithPath: "/tmp/app.aab"), serial: "R5CT20ABCDE", workDirectory: directory)
        let lines = runner.commandLines
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("bundletool build-apks --bundle=/tmp/app.aab --output=\(directory.path)/launchdot-"))
        XCTAssertTrue(lines[0].hasSuffix(".apks --connected-device --device-id=R5CT20ABCDE --overwrite --adb=/fake/bin/adb"))
        XCTAssertTrue(lines[1].hasPrefix("bundletool install-apks --apks=\(directory.path)/launchdot-"))
        XCTAssertTrue(lines[1].hasSuffix(".apks --device-id=R5CT20ABCDE --adb=/fake/bin/adb"))
    }

    func testDevicectlCommands() async throws {
        let runner = ScriptedCommandRunner()
        let client = DevicectlClient(invoker: invoker(runner))
        try await client.install(deviceID: "00008110-001A2B3C4D5E6F01", path: "/tmp/Runner.app")
        try await client.launch(deviceID: "00008110-001A2B3C4D5E6F01", bundleIdentifier: "com.isalab.atende.dev")
        XCTAssertEqual(runner.commandLines, [
            "xcrun devicectl device install app --device 00008110-001A2B3C4D5E6F01 /tmp/Runner.app",
            "xcrun devicectl device process launch --device 00008110-001A2B3C4D5E6F01 com.isalab.atende.dev"
        ])
    }
}
