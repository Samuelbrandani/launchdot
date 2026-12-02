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

    func testOnlyUnloadableAvdsGiveNoDevices() {
        let output = """
        Available Android Virtual Devices:

        The following Android Virtual Devices could not be loaded:
            Name: flutter_emulator
            Path: /Users/dev/.android/avd/flutter_emulator.avd
           Error: Missing system image for Google Play arm64-v8a flutter emulator.
        """
        XCTAssertEqual(AvdParser.avds(from: output), [])
    }

    func testSystemImagesWithCarriageReturnProgressAreParsed() {
        let output = "Loading package information...\rLoading local repository...\r[=====    ] 25% Loading local repository...\r\nInstalled packages:\n  system-images;android-34;google_apis;arm64-v8a | 14 | Google APIs ARM 64 v8a System Image | system-images/android-34/google_apis/arm64-v8a\n"
        XCTAssertEqual(AvdParser.systemImages(from: output).map(\.packageID), ["system-images;android-34;google_apis;arm64-v8a"])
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

    func testDeviceProfileWithSpacesKeepsWholeId() {
        let text = """
        Available Android Virtual Devices:
            Name: Nexus_5_API_30
          Device: Nexus 5 (Google)
            Path: /Users/dev/.android/avd/Nexus_5_API_30.avd
        """
        XCTAssertEqual(AvdParser.avds(from: text).first?.deviceProfile, "Nexus 5")
    }

    func testDeviceProfileWithoutManufacturerIsKept() {
        let text = """
            Name: Custom_AVD
          Device: custom_profile
        """
        XCTAssertEqual(AvdParser.avds(from: text).first?.deviceProfile, "custom_profile")
    }

    func testSystemImagesWithSameApiAndTagAreOrderedByAbi() {
        let text = """
          system-images;android-34;google_apis;x86_64     | 2 | Google APIs Intel x86_64 Atom System Image
          system-images;android-34;google_apis;arm64-v8a  | 2 | Google APIs ARM 64 v8a System Image
        """
        XCTAssertEqual(AvdParser.systemImages(from: text).map(\.abi), ["arm64-v8a", "x86_64"])
    }
}
