import XCTest
@testable import LaunchdotCore

final class DaemonRequestTests: XCTestCase {
    private struct DecodedRequest: Decodable, Equatable {
        let method: String
        let id: Int
        let params: DecodedParams?
    }

    private struct DecodedParams: Decodable, Equatable {
        let emulatorId: String?
        let coldBoot: Bool?
    }

    private func decode(_ line: String) throws -> DecodedRequest {
        XCTAssertTrue(line.hasSuffix("\n"))
        XCTAssertFalse(line.dropLast().contains("\n"))
        return try XCTUnwrap(JSONDecoder().decode([DecodedRequest].self, from: Data(line.utf8)).first)
    }

    func testEnableRequestOmitsParams() throws {
        let line = try DaemonRequest(method: .deviceEnable, params: nil, id: 1).encodedLine()
        XCTAssertEqual(try decode(line), DecodedRequest(method: "device.enable", id: 1, params: nil))
        XCTAssertFalse(line.contains("params"))
    }

    func testLaunchRequestCarriesEmulatorAndColdBoot() throws {
        let params = DaemonRequestParams(emulatorId: "Pixel_8", coldBoot: true)
        let line = try DaemonRequest(method: .emulatorLaunch, params: params, id: 4).encodedLine()
        XCTAssertEqual(
            try decode(line),
            DecodedRequest(method: "emulator.launch", id: 4, params: DecodedParams(emulatorId: "Pixel_8", coldBoot: true))
        )
    }

    func testShutdownRequest() throws {
        let line = try DaemonRequest(method: .daemonShutdown, params: nil, id: 9).encodedLine()
        XCTAssertEqual(try decode(line).method, "daemon.shutdown")
    }
}
