import XCTest
@testable import LaunchdotCore

final class ProviderRouterTests: XCTestCase {
    private static let viteManifest = #"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#
    private let router = ProviderRouter(environment: { ["PATH": "/opt/test/bin"] })

    private func configuredProjects(in temp: TempDirectory) throws -> [Project] {
        let config = try XCTUnwrap(try ConfigLoader.load(at: temp.url))
        return ConfigLoader.projects(from: config, root: temp.url).map(\.project)
    }

    private func commandProvider(for project: Project) async throws -> CommandProvider {
        let provider = try await router.provider(for: project)
        return try XCTUnwrap(provider as? CommandProvider)
    }

    private func assertRouterError(
        _ expected: ProviderRouterError,
        for project: Project,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await router.provider(for: project)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch let error as ProviderRouterError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error \(error)", file: file, line: line)
        }
    }

    private func firstDetection(at folder: URL) async -> DetectedProject? {
        for detector in ProviderRouter.detectors {
            if let detected = await detector.detect(at: folder) {
                return detected
            }
        }
        return nil
    }

    func testFlutterProjectGetsTheFlutterProvider() async throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("app")
        let provider = try await router.provider(for: Project(name: "app", root: root))
        XCTAssertEqual(provider.kind, .flutter)
        XCTAssertTrue(provider is FlutterProvider)
    }

    func testCommandBlockConfiguresTheCommandProvider() async throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "provider: command\npreset: expo\n")
        let project = try XCTUnwrap(try configuredProjects(in: temp).first)
        let provider = try await commandProvider(for: project)
        XCTAssertEqual(provider.config.preset, .expo)
        XCTAssertEqual(provider.environment, ["PATH": "/opt/test/bin"])
    }

    func testSameNamedBlocksAreMatchedByWorkingDirectory() async throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, """
        projects:
          - name: app
            provider: command
            cwd: web
            preset: vite
          - name: app
            provider: command
            cwd: mobile
            preset: expo
        """)
        let projects = try configuredProjects(in: temp)
        XCTAssertEqual(projects.count, 2)
        XCTAssertEqual(projects[0].name, projects[1].name)
        let web = try await commandProvider(for: projects[0])
        let mobile = try await commandProvider(for: projects[1])
        XCTAssertEqual(web.config.preset, .vite)
        XCTAssertEqual(mobile.config.preset, .expo)
    }

    func testDetectedProjectWithoutConfigUsesItsPreset() async throws {
        let temp = try TempDirectory()
        try temp.write("package.json", Self.viteManifest)
        let provider = try await commandProvider(for: Project(name: "site", root: temp.url, provider: .command))
        XCTAssertEqual(provider.config, CommandProviderConfig(preset: .vite))
    }

    func testConfigWithoutACommandBlockIsRejected() async throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "provider: flutter\n")
        try temp.write("package.json", Self.viteManifest)
        let project = Project(name: "site", root: temp.url, provider: .command)
        await assertRouterError(.noCommandConfiguration(projectName: "site"), for: project)
    }

    func testCommandProjectWithNothingToRunIsRejected() async throws {
        let temp = try TempDirectory()
        let project = Project(name: "bare", root: temp.url, provider: .command)
        await assertRouterError(.noCommandConfiguration(projectName: "bare"), for: project)
    }

    func testUnreadableConfigIsReportedInsteadOfDetected() async throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "projects: [\n")
        try temp.write("package.json", Self.viteManifest)
        let project = Project(name: "site", root: temp.url, provider: .command)
        do {
            _ = try await router.provider(for: project)
            XCTFail("Expected an invalid configuration error")
        } catch ProviderRouterError.invalidConfiguration(let projectName, _) {
            XCTAssertEqual(projectName, "site")
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testCommandDevicesRunTheDevicesCommandInTheRunDirectory() async throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, """
        provider: command
        cwd: app
        run: "true"
        devices: "cat devices.txt"
        devicesFormat: lines
        """)
        try temp.write("app/devices.txt", "sim-1\tiPhone 17\nemulator-5554\tPixel 9\n")
        let project = try XCTUnwrap(try configuredProjects(in: temp).first)
        let shellRouter = ProviderRouter(environment: { ["PATH": "/usr/bin:/bin"] })
        let devices = try await shellRouter.commandDevices(for: project)
        XCTAssertEqual(devices.map(\.id), ["sim-1", "emulator-5554"])
        XCTAssertEqual(devices.map(\.name), ["iPhone 17", "Pixel 9"])
    }

    func testFlutterProjectsHaveNoCommandDevices() async throws {
        let devices = try await router.commandDevices(for: Project(name: "app", root: URL(fileURLWithPath: "/tmp/app")))
        XCTAssertTrue(devices.isEmpty)
    }

    func testDetectorsFindFlutterAndCommandProjects() async throws {
        let temp = try TempDirectory()
        let app = try temp.flutterProject("app")
        let site = try temp.makeDirectory("site")
        try temp.write("site/package.json", Self.viteManifest)
        let detectedApp = await firstDetection(at: app)
        let detectedSite = await firstDetection(at: site)
        XCTAssertEqual(detectedApp?.project.provider, .flutter)
        XCTAssertEqual(detectedSite?.project.provider, .command)
    }

    func testFlutterWinsAFolderThatHasBoth() async throws {
        let temp = try TempDirectory()
        let app = try temp.flutterProject("app")
        try temp.write("app/package.json", Self.viteManifest)
        let detected = await firstDetection(at: app)
        XCTAssertEqual(detected?.project.provider, .flutter)
    }
}
