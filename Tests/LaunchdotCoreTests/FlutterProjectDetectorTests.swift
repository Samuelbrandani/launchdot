import XCTest
@testable import LaunchdotCore

extension TempDirectory {
    static let flutterPubspec = """
    name: demo
    description: demo app
    environment:
      sdk: ">=3.0.0 <4.0.0"
    dependencies:
      flutter:
        sdk: flutter
      cupertino_icons: ^1.0.2
      remote_package:
        git:
          url: https://example.com/x.git
    dev_dependencies:
      flutter_test:
        sdk: flutter
    flutter:
      uses-material-design: true
    """

    static let dartOnlyPubspec = """
    name: cli_tool
    environment:
      sdk: ">=3.0.0 <4.0.0"
    dependencies:
      args: ^2.4.0
      path:
    """

    @discardableResult
    func flutterProject(
        _ relative: String,
        mains: [String] = ["lib/main.dart"],
        gradleFlavors: [String] = []
    ) throws -> URL {
        let root = try makeDirectory(relative)
        try write("\(relative)/pubspec.yaml", Self.flutterPubspec)
        for main in mains {
            try write("\(relative)/\(main)", "void main() {}")
        }
        if !gradleFlavors.isEmpty {
            let blocks = gradleFlavors.map { "\($0) { dimension \"env\" }" }.joined(separator: "\n        ")
            try write(
                "\(relative)/android/app/build.gradle",
                "android {\n    productFlavors {\n        \(blocks)\n    }\n}\n"
            )
        }
        return root
    }
}

final class FlutterProjectDetectorTests: XCTestCase {
    private let detector = FlutterProjectDetector()

    func testFolderWithoutPubspecIsNotAProject() throws {
        let temp = try TempDirectory()
        XCTAssertNil(detector.detect(at: temp.url))
    }

    func testDartOnlyPubspecIsNotAFlutterProject() throws {
        let temp = try TempDirectory()
        try temp.write("pubspec.yaml", TempDirectory.dartOnlyPubspec)
        XCTAssertNil(detector.detect(at: temp.url))
    }

    func testBrokenPubspecIsNotAFlutterProject() throws {
        let temp = try TempDirectory()
        try temp.write("pubspec.yaml", "dependencies: [")
        XCTAssertNil(detector.detect(at: temp.url))
    }

    func testPlainFlutterProjectGetsDefaultTarget() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("my_app")

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.project.name, "my_app")
        XCTAssertEqual(detected.project.root, root)
        XCTAssertEqual(detected.project.provider, .flutter)
        XCTAssertNil(detected.project.workingDirectory)
        XCTAssertFalse(detected.project.usesFVM)
        XCTAssertEqual(detected.source, .detected)
        XCTAssertEqual(detected.targets, [Target(name: "default")])
    }

    func testEntriesAndFlavorsBecomeTargets() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject(
            "isa",
            mains: ["lib/main_stage.dart", "lib/main_dev.dart", "lib/main.dart"],
            gradleFlavors: ["dev", "stage", "prod"]
        )

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.targets, [
            Target(name: "dev", flavor: "dev", entry: "lib/main_dev.dart"),
            Target(name: "stage", flavor: "stage", entry: "lib/main_stage.dart"),
            Target(name: "prod", flavor: "prod")
        ])
    }

    func testEntriesWithoutFlavorsKeepDefaultAndHaveNoFlavor() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("app", mains: ["lib/main.dart", "lib/main_demo.dart"])

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.targets, [
            Target(name: "default"),
            Target(name: "demo", entry: "lib/main_demo.dart")
        ])
    }

    func testKotlinGradleFileIsRead() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("kts", mains: ["lib/main.dart"])
        try temp.write("kts/android/app/build.gradle.kts", "android { productFlavors { create(\"qa\") { } } }")

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.targets, [Target(name: "qa", flavor: "qa")])
    }

    func testProjectWithoutAnyEntryStillHasADefaultTarget() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("bare", mains: [])
        let detected = try XCTUnwrap(detector.detect(at: root))
        XCTAssertEqual(detected.targets, [Target(name: "default")])
    }

    func testFvmrcInRootEnablesFVM() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("pinned")
        try temp.write("pinned/.fvmrc", "{\"flutter\": \"3.24.0\"}")
        XCTAssertTrue(try XCTUnwrap(detector.detect(at: root)).project.usesFVM)
    }

    func testFvmrcInParentFolderEnablesFVM() throws {
        let temp = try TempDirectory()
        try temp.write(".fvmrc", "{\"flutter\": \"3.24.0\"}")
        let root = try temp.flutterProject("packages/app")
        XCTAssertTrue(try XCTUnwrap(detector.detect(at: root)).project.usesFVM)
    }

    func testFlutterProviderIsAProjectDetector() async throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("via_provider")
        let detector: any ProjectDetector = FlutterProvider(environment: [:])
        let detected = await detector.detect(at: root)
        XCTAssertEqual(detected?.project.name, "via_provider")
    }
}
