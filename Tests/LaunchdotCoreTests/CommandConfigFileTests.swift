import XCTest
@testable import LaunchdotCore

final class CommandConfigFileTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ content: String) throws {
        try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testCommandBlockDecodesFromYaml() throws {
        try write(ConfigLoader.fileName, """
        provider: command
        preset: expo
        devices: "xcrun simctl list devices booted -j"
        devicesFormat: simctl-json
        keys:
          restart: R
          stop: "^C"
        ready: "Logs for your project will appear below"
        """)
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        let command = try XCTUnwrap(config.blocks.first?.command)
        XCTAssertEqual(command.preset, .expo)
        XCTAssertEqual(command.devicesFormat, .simctlJSON)
        XCTAssertEqual(command.keys, CommandKeys(reload: nil, restart: "R", stop: "^C"))
        XCTAssertEqual(command.ready, "Logs for your project will appear below")
    }

    func testEachProjectsEntryGetsItsOwnCommand() throws {
        try write(ConfigLoader.fileName, """
        projects:
          - name: web
            provider: command
            preset: vite
          - name: app
            provider: flutter
            cwd: packages/app
        """)
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        XCTAssertEqual(config.blocks.count, 2)
        XCTAssertEqual(config.blocks[0].command?.preset, .vite)
        XCTAssertNil(config.blocks[1].command)
    }

    func testCommandBlockBecomesACommandProject() throws {
        try write(ConfigLoader.fileName, "provider: command\npreset: vite\n")
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        let projects = ConfigLoader.projects(from: config, root: root)
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects.first?.project.provider, .command)
        XCTAssertEqual(projects.first?.targets, [Target(name: "default")])
        XCTAssertEqual(projects.first?.source, .file)
    }

    func testFlutterBlockHasNoCommand() throws {
        try write(ConfigLoader.fileName, "provider: flutter\ncwd: packages/app\n")
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        XCTAssertNil(config.blocks.first?.command)
    }

    func testProviderComesFromConfigWhenPresent() throws {
        try write(ConfigLoader.fileName, "provider: command\npreset: expo\n")
        let config = try ConfigLoader.load(at: root)
        let provider = CommandProvider.provider(forRoot: root, block: config?.blocks.first, environment: [:])
        XCTAssertEqual(provider?.config.preset, .expo)
    }

    func testProviderFallsBackToDetectionWithoutConfig() throws {
        try write("package.json", #"{"devDependencies":{"vite":"^5.4.0"}}"#)
        let provider = CommandProvider.provider(forRoot: root, block: nil, environment: [:])
        XCTAssertEqual(provider?.config, CommandProviderConfig(preset: .vite))
    }

    func testNonCommandConfigNeverFallsBackToDetection() throws {
        try write(ConfigLoader.fileName, "provider: flutter\n")
        try write("package.json", #"{"devDependencies":{"vite":"^5.4.0"}}"#)
        let config = try ConfigLoader.load(at: root)
        XCTAssertNil(CommandProvider.provider(forRoot: root, block: config?.blocks.first, environment: [:]))
    }

    func testNoConfigAndNoManifestMeansNoProvider() {
        XCTAssertNil(CommandProvider.provider(forRoot: root, block: nil, environment: [:]))
    }
}
