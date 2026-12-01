import XCTest
@testable import LaunchdotCore

final class ConfigLoaderTests: XCTestCase {
    private let isaExample = """
    provider: flutter
    cwd: packages/app
    fvm: auto
    web:
      port: 8080
    targets:
      dev:   { flavor: dev,   entry: lib/main_dev.dart }
      stage: { flavor: stage, entry: lib/main_stage.dart }
      prod:  { flavor: prod,  entry: lib/main_prod.dart }
      field: { flavor: dev,   entry: lib/main_dev.dart, defines: { ISA_FIELD_LOG: "true" } }
    """

    private func load(_ yaml: String, in temp: TempDirectory) throws -> [DetectedProject] {
        try temp.write(ConfigLoader.fileName, yaml)
        let config = try XCTUnwrap(try ConfigLoader.load(at: temp.url))
        return ConfigLoader.projects(from: config, root: temp.url)
    }

    func testMissingFileYieldsNil() throws {
        let temp = try TempDirectory()
        XCTAssertNil(try ConfigLoader.load(at: temp.url))
    }

    func testSpecExampleKeepsTargetOrderAndAppliesWebPort() throws {
        let temp = try TempDirectory()

        let projects = try load(isaExample, in: temp)

        XCTAssertEqual(projects.count, 1)
        let detected = projects[0]
        XCTAssertEqual(detected.source, .file)
        XCTAssertEqual(detected.project.name, temp.url.lastPathComponent)
        XCTAssertEqual(detected.project.root, temp.url)
        XCTAssertEqual(detected.project.workingDirectory, "packages/app")
        XCTAssertEqual(detected.project.provider, .flutter)
        XCTAssertFalse(detected.project.usesFVM)
        XCTAssertEqual(detected.targets.map(\.name), ["dev", "stage", "prod", "field"])
        XCTAssertEqual(detected.targets[0], Target(name: "dev", flavor: "dev", entry: "lib/main_dev.dart", webPort: 8080))
        XCTAssertEqual(detected.targets[3].defines, ["ISA_FIELD_LOG": "true"])
        XCTAssertEqual(detected.targets[3].flavor, "dev")
    }

    func testFvmAutoLooksForFvmrcInRootAndRunDirectory() throws {
        let temp = try TempDirectory()
        try temp.write(".fvmrc", "{}")
        XCTAssertTrue(try load(isaExample, in: temp)[0].project.usesFVM)
    }

    func testExplicitFvmSettingsOverrideDetection() throws {
        let temp = try TempDirectory()
        try temp.write(".fvmrc", "{}")
        XCTAssertFalse(try load("fvm: false", in: temp)[0].project.usesFVM)
        XCTAssertTrue(try load("fvm: true", in: temp)[0].project.usesFVM)
    }

    func testMultiProjectList() throws {
        let temp = try TempDirectory()
        let yaml = """
        projects:
          - name: app
            cwd: packages/app
            targets:
              dev: { flavor: dev }
          - name: admin
            cwd: ./packages/admin/
            fvm: true
        """

        let projects = try load(yaml, in: temp)

        XCTAssertEqual(projects.map(\.project.name), ["app", "admin"])
        XCTAssertEqual(projects[1].project.workingDirectory, "packages/admin")
        XCTAssertTrue(projects[1].project.usesFVM)
        XCTAssertEqual(projects[0].targets, [Target(name: "dev", flavor: "dev")])
        XCTAssertNotEqual(projects[0].project.id, projects[1].project.id)
    }

    func testProjectInListWithoutNameIsRejected() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "projects:\n  - cwd: packages/app\n")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url)) { error in
            guard case ConfigError.invalid = error else { return XCTFail("unexpected error \(error)") }
        }
    }

    func testBlockWithoutTargetsFallsBackToFlutterDetectionInItsDirectory() throws {
        let temp = try TempDirectory()
        try temp.flutterProject("packages/app", mains: ["lib/main_dev.dart"], gradleFlavors: ["dev", "prod"])

        let projects = try load("cwd: packages/app\nweb:\n  port: 9000\n", in: temp)

        XCTAssertEqual(projects[0].targets, [
            Target(name: "dev", flavor: "dev", entry: "lib/main_dev.dart", webPort: 9000),
            Target(name: "prod", flavor: "prod", webPort: 9000)
        ])
    }

    func testTargetLevelWebPortWinsOverProjectLevel() throws {
        let temp = try TempDirectory()
        let yaml = """
        web:
          port: 8080
        targets:
          a: { }
          b: { webPort: 9090 }
        """
        let projects = try load(yaml, in: temp)
        XCTAssertEqual(projects[0].targets.map(\.webPort), [8080, 9090])
    }

    func testEmptyAndCommentOnlyFilesAreAutoDetectedMarkers() throws {
        let temp = try TempDirectory()
        try temp.flutterProject("", mains: ["lib/main.dart"])
        for content in ["", "# nothing yet\n\n"] {
            let projects = try load(content, in: temp)
            XCTAssertEqual(projects.count, 1)
            XCTAssertEqual(projects[0].targets, [Target(name: "default")])
            XCTAssertEqual(projects[0].source, .file)
        }
    }

    func testUnquotedScalarsInDefinesBecomeStrings() throws {
        let temp = try TempDirectory()
        let yaml = """
        targets:
          t:
            defines: { ENABLED: true, PORT: 8080 }
            args: [--no-pub, --verbose]
        """
        let target = try load(yaml, in: temp)[0].targets[0]
        XCTAssertEqual(target.defines, ["ENABLED": "true", "PORT": "8080"])
        XCTAssertEqual(target.extraArguments, ["--no-pub", "--verbose"])
    }

    func testCommandProviderBlockIgnoresItsOwnKeys() throws {
        let temp = try TempDirectory()
        let yaml = """
        provider: command
        run: "npx expo run:ios --device {device}"
        devices: "xcrun simctl list devices booted -j"
        devicesFormat: simctl-json
        keys:
          reload: "r"
        """
        let detected = try load(yaml, in: temp)[0]
        XCTAssertEqual(detected.project.provider, .command)
        XCTAssertEqual(detected.targets, [Target(name: "default")])
    }

    func testInvalidYamlThrowsConfigError() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "targets: [")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url)) { error in
            guard case ConfigError.invalid(let path, _) = error else { return XCTFail("unexpected error \(error)") }
            XCTAssertTrue(path.hasSuffix(ConfigLoader.fileName))
        }
    }

    func testUnknownProviderThrows() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "provider: gradle\n")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url))
    }

    func testInvalidFvmValueThrows() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "fvm: sometimes\n")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url))
    }
}
