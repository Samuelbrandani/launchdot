import XCTest
@testable import LaunchdotCore

final class AppArtifactTests: XCTestCase {
    func testKindFromExtensionIsCaseInsensitive() {
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.APK"))?.kind, .apk)
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.aab"))?.kind, .aab)
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/Runner.app"))?.kind, .app)
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/App.ipa"))?.kind, .ipa)
        XCTAssertNil(AppArtifact(url: URL(fileURLWithPath: "/tmp/readme.txt")))
    }

    func testApkTargetsOnlyBootedAndroidDevices() throws {
        let apk = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.apk")))
        XCTAssertTrue(apk.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: false))
        XCTAssertTrue(apk.isInstallable(on: TestDevices.runningEmulator, bundletoolAvailable: false))
        XCTAssertFalse(apk.isInstallable(on: TestDevices.stoppedEmulator, bundletoolAvailable: false))
        XCTAssertFalse(apk.isInstallable(on: TestDevices.simulator, bundletoolAvailable: false))
    }

    func testAabNeedsBundletool() throws {
        let aab = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.aab")))
        XCTAssertFalse(aab.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: false))
        XCTAssertTrue(aab.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: true))
    }

    func testAppTargetsSimulatorsAndPhones() throws {
        let app = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/Runner.app")))
        XCTAssertTrue(app.isInstallable(on: TestDevices.simulator, bundletoolAvailable: false))
        XCTAssertTrue(app.isInstallable(on: TestDevices.iPhone, bundletoolAvailable: false))
        XCTAssertFalse(app.isInstallable(on: TestDevices.shutdownSimulator, bundletoolAvailable: false))
        XCTAssertFalse(app.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: false))
    }

    func testIpaTargetsOnlyPhysicalIPhones() throws {
        let ipa = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/App.ipa")))
        XCTAssertTrue(ipa.isInstallable(on: TestDevices.iPhone, bundletoolAvailable: false))
        XCTAssertFalse(ipa.isInstallable(on: TestDevices.simulator, bundletoolAvailable: false))
    }

    func testEligibleDevicesFiltersAndKeepsOrder() throws {
        let apk = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.apk")))
        let all = [TestDevices.simulator, TestDevices.androidPhone, TestDevices.stoppedEmulator, TestDevices.runningEmulator, TestDevices.chrome]
        XCTAssertEqual(apk.eligibleDevices(among: all, bundletoolAvailable: false).map(\.id), ["R5CT20ABCDE", "emulator-5554"])
    }
}
