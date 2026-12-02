import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class CreateDeviceModelTests: XCTestCase {
    private let runtimesJSON = """
    {"runtimes":[
      {"identifier":"com.apple.CoreSimulator.SimRuntime.iOS-18-2","name":"iOS 18.2","version":"18.2","isAvailable":true,
       "supportedDeviceTypes":[{"identifier":"type.iPhone16","name":"iPhone 16"},{"identifier":"type.iPhone16ProMax","name":"iPhone 16 Pro Max"}]},
      {"identifier":"com.apple.CoreSimulator.SimRuntime.iOS-17-5","name":"iOS 17.5","version":"17.5","isAvailable":true,
       "supportedDeviceTypes":[{"identifier":"type.iPhone15Pro","name":"iPhone 15 Pro"}]}
    ]}
    """

    private let installedImages = """
    Installed packages:
      Path | Version | Description | Location
      ------- | ------- | ------- | -------
      system-images;android-34;google_apis;arm64-v8a | 14 | Google APIs ARM 64 v8a System Image | system-images/android-34/google_apis/arm64-v8a
    """

    private func makeModel(locator: ToolLocator = .everythingPresent, failCreate: Bool = false) -> (CreateDeviceModel, StubCommandRunner) {
        let runtimes = runtimesJSON
        let images = installedImages
        let runner = StubCommandRunner { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j runtimes available": return .ok(runtimes)
            case "sdkmanager --list_installed": return .ok(images)
            case "avdmanager list device -c": return .ok("medium_phone\npixel_8\n")
            default: return failCreate ? .fail("create failed") : .ok("C0FFEE00-0000-4000-8000-000000000001\n")
            }
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: locator)
        return (CreateDeviceModel(toolbox: toolbox), runner)
    }

    func testLoadSelectsSensibleDefaults() async {
        let (model, _) = makeModel()
        await model.load()
        XCTAssertEqual(model.runtimes.map(\.name), ["iOS 18.2", "iOS 17.5"])
        XCTAssertEqual(model.selectedRuntimeID, "com.apple.CoreSimulator.SimRuntime.iOS-18-2")
        XCTAssertEqual(model.selectedDeviceTypeID, "type.iPhone16")
        XCTAssertEqual(model.selectedSystemImageID, "system-images;android-34;google_apis;arm64-v8a")
        XCTAssertEqual(model.selectedProfile, "pixel_8")
        XCTAssertFalse(model.isLoading)
    }

    func testDeviceTypesFollowTheRuntime() async {
        let (model, _) = makeModel()
        await model.load()
        XCTAssertEqual(model.deviceTypes.map(\.name), ["iPhone 16", "iPhone 16 Pro Max"])
        model.selectDeviceType("type.iPhone16ProMax")
        model.selectRuntime("com.apple.CoreSimulator.SimRuntime.iOS-18-2")
        XCTAssertEqual(model.selectedDeviceTypeID, "type.iPhone16ProMax")
        model.selectRuntime("com.apple.CoreSimulator.SimRuntime.iOS-17-5")
        XCTAssertEqual(model.deviceTypes.map(\.name), ["iPhone 15 Pro"])
        XCTAssertEqual(model.selectedDeviceTypeID, "type.iPhone15Pro")
    }

    func testCreateNeedsAName() async {
        let (model, _) = makeModel()
        await model.load()
        XCTAssertFalse(model.canCreate)
        model.name = "  "
        XCTAssertFalse(model.canCreate)
        model.name = "QA iPhone"
        XCTAssertTrue(model.canCreate)
    }

    func testCreatesASimulator() async {
        let (model, runner) = makeModel()
        await model.load()
        model.name = " QA iPhone "
        let created = await model.create()
        XCTAssertTrue(created)
        XCTAssertTrue(runner.commandLines.contains(
            "xcrun simctl create QA iPhone type.iPhone16 com.apple.CoreSimulator.SimRuntime.iOS-18-2"
        ))
        XCTAssertNil(model.errorMessage)
    }

    func testCreatesAnEmulator() async {
        let (model, runner) = makeModel()
        await model.load()
        model.platform = .androidEmulator
        model.name = "QA_Pixel"
        let created = await model.create()
        XCTAssertTrue(created)
        XCTAssertTrue(runner.commandLines.contains(
            "avdmanager create avd -n QA_Pixel -k system-images;android-34;google_apis;arm64-v8a -d pixel_8"
        ))
    }

    func testFailureIsExposedAndReturnsFalse() async {
        let (model, _) = makeModel(failCreate: true)
        await model.load()
        model.name = "QA"
        let created = await model.create()
        XCTAssertFalse(created)
        XCTAssertEqual(model.errorMessage, "xcrun failed: create failed")
        XCTAssertFalse(model.isCreating)
    }

    func testEmulatorNameWithSpacesIsRejectedByTheClient() async {
        let (model, _) = makeModel()
        await model.load()
        model.platform = .androidEmulator
        model.name = "QA Pixel"
        let created = await model.create()
        XCTAssertFalse(created)
        XCTAssertEqual(model.errorMessage, "\"QA Pixel\" is not a valid name. Use letters, digits, dot, dash and underscore.")
    }

    func testEmptyStatesExplainWhatIsMissing() async {
        let (model, _) = makeModel(locator: .nothingPresent)
        await model.load()
        XCTAssertEqual(model.emptyStateMessage, "No iOS runtimes found. Install one in Xcode under Settings > Components.")
        model.platform = .androidEmulator
        XCTAssertEqual(model.emptyStateMessage, "No Android system images installed. Install one with sdkmanager.")
        XCTAssertFalse(model.canCreate)
    }
}
