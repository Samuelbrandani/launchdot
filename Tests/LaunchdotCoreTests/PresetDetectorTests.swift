import XCTest
@testable import LaunchdotCore

final class PresetDetectorTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeManifest(_ json: String) throws {
        try json.write(to: directory.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    }

    func testExpoWinsOverReactNative() throws {
        try writeManifest(#"{"name":"mobile","dependencies":{"expo":"~52.0.0","react-native":"0.76.0"}}"#)
        XCTAssertEqual(PresetDetector.preset(at: directory), .expo)
    }

    func testReactNativeInDependencies() throws {
        try writeManifest(#"{"dependencies":{"react-native":"0.76.0"}}"#)
        XCTAssertEqual(PresetDetector.preset(at: directory), .reactNative)
    }

    func testViteInDevDependencies() throws {
        try writeManifest(#"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#)
        XCTAssertEqual(PresetDetector.preset(at: directory), .vite)
    }

    func testUnrelatedPackageIsNotDetected() throws {
        try writeManifest(#"{"name":"lib","dependencies":{"lodash":"4.17.21"}}"#)
        XCTAssertNil(PresetDetector.preset(at: directory))
    }

    func testMissingOrBrokenManifestIsNotDetected() throws {
        XCTAssertNil(PresetDetector.preset(at: directory))
        try writeManifest("{ nope")
        XCTAssertNil(PresetDetector.preset(at: directory))
    }

    func testProviderDetectReturnsCommandProject() async throws {
        try writeManifest(#"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#)
        let provider = CommandProvider(config: CommandProviderConfig(), environment: [:])
        let detected = await provider.detect(at: directory)
        XCTAssertEqual(detected?.project.name, "site")
        XCTAssertEqual(detected?.project.provider, .command)
        XCTAssertEqual(detected?.project.root, directory)
        XCTAssertEqual(detected?.targets, [Target(name: "default")])
        XCTAssertEqual(detected?.source, .detected)
    }

    func testProjectNameFallsBackToFolderName() async throws {
        try writeManifest(#"{"dependencies":{"expo":"~52.0.0"}}"#)
        let provider = CommandProvider(config: CommandProviderConfig(), environment: [:])
        let detected = await provider.detect(at: directory)
        XCTAssertEqual(detected?.project.name, directory.lastPathComponent)
    }

    func testProviderDetectIgnoresNonMatchingFolder() async {
        let provider = CommandProvider(config: CommandProviderConfig(), environment: [:])
        let detected = await provider.detect(at: directory)
        XCTAssertNil(detected)
    }
}
