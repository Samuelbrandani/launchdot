import XCTest
@testable import LaunchdotCore

final class AvdParserTests: XCTestCase {
    func testAvdsAreParsedAndBrokenOnesIgnored() throws {
        let avds = AvdParser.avds(from: try Fixture.text("avdmanager-list-avd.txt"))
        XCTAssertEqual(avds.map(\.name), ["Pixel_8_API_34", "Pixel_Tablet_API_35"])
    }

    func testAvdFields() throws {
        let avds = AvdParser.avds(from: try Fixture.text("avdmanager-list-avd.txt"))
        XCTAssertEqual(avds[0].deviceProfile, "pixel_8")
        XCTAssertEqual(avds[0].path, "/Users/dev/.android/avd/Pixel_8_API_34.avd")
        XCTAssertEqual(avds[0].target, "Google APIs (Google Inc.)")
        XCTAssertEqual(avds[0].tagABI, "google_apis/arm64-v8a")
        XCTAssertEqual(avds[1].tagABI, "google_apis_playstore/arm64-v8a")
    }

    func testAvdBecomesAnAvailableEmulatorDevice() throws {
        let avd = try XCTUnwrap(AvdParser.avds(from: try Fixture.text("avdmanager-list-avd.txt")).first)
        XCTAssertEqual(avd.device, Device(id: "Pixel_8_API_34", name: "Pixel 8 API 34", platform: .android, kind: .emulator, state: .available))
    }

    func testNoAvds() {
        XCTAssertEqual(AvdParser.avds(from: "Available Android Virtual Devices:\n"), [])
    }

    func testSystemImagesNewestApiFirst() throws {
        let images = AvdParser.systemImages(from: try Fixture.text("sdkmanager-list-installed.txt"))
        XCTAssertEqual(images.map(\.packageID), [
            "system-images;android-35;google_apis_playstore;arm64-v8a",
            "system-images;android-34;google_apis;arm64-v8a"
        ])
    }

    func testSystemImageFields() throws {
        let image = try XCTUnwrap(AvdParser.systemImages(from: try Fixture.text("sdkmanager-list-installed.txt")).last)
        XCTAssertEqual(image.apiLevel, "android-34")
        XCTAssertEqual(image.tag, "google_apis")
        XCTAssertEqual(image.abi, "arm64-v8a")
        XCTAssertEqual(image.description, "Google APIs ARM 64 v8a System Image")
    }

    func testDeviceProfilesOnePerLine() throws {
        let profiles = AvdParser.deviceProfiles(from: try Fixture.text("avdmanager-list-device-compact.txt"))
        XCTAssertEqual(profiles, ["medium_phone", "pixel_8", "pixel_8_pro", "pixel_tablet", "Nexus 5", "tv_1080p"])
    }
}
