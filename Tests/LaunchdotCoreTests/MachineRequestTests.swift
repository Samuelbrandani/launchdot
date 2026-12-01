import XCTest
@testable import LaunchdotCore

final class MachineRequestTests: XCTestCase {
    private struct DecodedRequest: Decodable, Equatable {
        let method: String
        let id: Int
        let params: DecodedParams
    }

    private struct DecodedParams: Decodable, Equatable {
        let appId: String
        let fullRestart: Bool?
        let pause: Bool?
    }

    private func decode(_ line: String) throws -> DecodedRequest {
        XCTAssertTrue(line.hasSuffix("\n"))
        XCTAssertFalse(line.dropLast().contains("\n"))
        return try XCTUnwrap(JSONDecoder().decode([DecodedRequest].self, from: Data(line.utf8)).first)
    }

    func testHotReloadRequest() throws {
        let line = try MachineRequest.restart(appId: "a1", fullRestart: false, id: 7).encodedLine()
        XCTAssertEqual(try decode(line), DecodedRequest(method: "app.restart", id: 7, params: DecodedParams(appId: "a1", fullRestart: false, pause: false)))
    }

    func testHotRestartRequest() throws {
        let line = try MachineRequest.restart(appId: "a1", fullRestart: true, id: 8).encodedLine()
        XCTAssertEqual(try decode(line).params.fullRestart, true)
    }

    func testStopRequestOmitsRestartFields() throws {
        let line = try MachineRequest.stop(appId: "a1", id: 9).encodedLine()
        XCTAssertEqual(try decode(line), DecodedRequest(method: "app.stop", id: 9, params: DecodedParams(appId: "a1", fullRestart: nil, pause: nil)))
        XCTAssertFalse(line.contains("fullRestart"))
    }
}
