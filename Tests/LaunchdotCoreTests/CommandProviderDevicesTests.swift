import XCTest
@testable import LaunchdotCore

final class CommandProviderDevicesTests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment

    func testListDevicesRunsEverySourceAndMergesResults() async throws {
        let lines = try CommandFixtures.url("lines.txt")
        let config = CommandProviderConfig(
            devices: "cat \(ShellQuoting.quote(lines.path))",
            devicesFormat: .lines,
            devicesPlatform: .web,
            run: "true"
        )
        let devices = try await CommandProvider(config: config, environment: environment)
            .listDevices(in: FileManager.default.temporaryDirectory)
        XCTAssertEqual(devices.map(\.id), ["sim-1", "browser", "chrome"])
        XCTAssertTrue(devices.allSatisfy { $0.platform == .web && $0.kind == .browser })
    }

    func testListDevicesReportsFailingCommand() async {
        let config = CommandProviderConfig(devices: "exit 7", run: "true")
        do {
            _ = try await CommandProvider(config: config, environment: environment)
                .listDevices(in: FileManager.default.temporaryDirectory)
            XCTFail("Expected listDevices to throw")
        } catch let error as CommandProviderError {
            XCTAssertEqual(error, .deviceCommandFailed(command: "exit 7", status: 7))
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testListDevicesKeepsResultsWhenAnotherSourceFails() async throws {
        let config = CommandProviderConfig(devices: "true", run: "true")
        let sources = [
            DeviceSource(command: "exit 127", format: .lines, platform: .ios),
            DeviceSource(command: "printf 'a\\tAlpha\\n'", format: .lines, platform: .web),
        ]
        let devices = try await CommandProvider(config: config, environment: environment)
            .listDevices(from: sources, in: FileManager.default.temporaryDirectory)
        XCTAssertEqual(devices.map(\.id), ["a"])
    }

    func testListDevicesThrowsFirstErrorWhenEverySourceFails() async {
        let config = CommandProviderConfig(devices: "true", run: "true")
        let sources = [
            DeviceSource(command: "exit 3", format: .lines, platform: .ios),
            DeviceSource(command: "exit 4", format: .lines, platform: .android),
        ]
        do {
            _ = try await CommandProvider(config: config, environment: environment)
                .listDevices(from: sources, in: FileManager.default.temporaryDirectory)
            XCTFail("Expected listDevices to throw")
        } catch let error as CommandProviderError {
            XCTAssertEqual(error, .deviceCommandFailed(command: "exit 3", status: 3))
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testDevicesStreamYieldsOnceThenFinishes() async throws {
        let config = CommandProviderConfig(devices: "printf 'a\\tAlpha\\n'", devicesFormat: .lines, run: "true")
        var iterator = CommandProvider(config: config, environment: environment).devices().makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first?.map(\.id), ["a"])
        let second = await iterator.next()
        XCTAssertNil(second)
    }
}
