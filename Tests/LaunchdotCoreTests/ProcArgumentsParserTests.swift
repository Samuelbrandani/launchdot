import XCTest
@testable import LaunchdotCore

final class ProcArgumentsParserTests: XCTestCase {
    private func buffer(argc: Int32, path: String, padding: Int, arguments: [String], environment: [String]) -> [UInt8] {
        var bytes = withUnsafeBytes(of: argc) { Array($0) }
        bytes += Array(path.utf8) + [0]
        bytes += [UInt8](repeating: 0, count: padding)
        for text in arguments + environment {
            bytes += Array(text.utf8) + [0]
        }
        return bytes
    }

    private func parse(_ bytes: [UInt8]) -> ProcessCommandLine? {
        bytes.withUnsafeBytes { ProcArgumentsParser.parse($0) }
    }

    func testParsesPathAndArgumentsSkippingPaddingAndEnvironment() {
        let bytes = buffer(
            argc: 3,
            path: "/opt/flutter/bin/cache/dart-sdk/bin/dart",
            padding: 3,
            arguments: ["dart", "--packages=/x", "run"],
            environment: ["PATH=/usr/bin", "HOME=/Users/me"]
        )
        XCTAssertEqual(parse(bytes), ProcessCommandLine(
            executablePath: "/opt/flutter/bin/cache/dart-sdk/bin/dart",
            arguments: ["dart", "--packages=/x", "run"]
        ))
    }

    func testKeepsEmptyArgumentInTheMiddle() {
        let bytes = buffer(argc: 3, path: "/bin/echo", padding: 1, arguments: ["echo", "", "end"], environment: [])
        XCTAssertEqual(parse(bytes)?.arguments, ["echo", "", "end"])
    }

    func testZeroArguments() {
        let bytes = buffer(argc: 0, path: "/sbin/launchd", padding: 2, arguments: [], environment: ["A=1"])
        XCTAssertEqual(parse(bytes), ProcessCommandLine(executablePath: "/sbin/launchd", arguments: []))
    }

    func testTruncatedBufferReturnsWhatIsAvailable() {
        var bytes = buffer(argc: 3, path: "/bin/sh", padding: 1, arguments: ["sh", "-c"], environment: [])
        bytes += Array("scr".utf8)
        XCTAssertEqual(parse(bytes)?.arguments, ["sh", "-c", "scr"])
    }

    func testBufferShorterThanArgumentCountIsRejected() {
        XCTAssertNil(parse([1, 0]))
        XCTAssertNil(parse([]))
    }

    func testNegativeArgumentCountIsRejected() {
        let bytes = buffer(argc: -1, path: "/bin/sh", padding: 1, arguments: ["sh"], environment: [])
        XCTAssertNil(parse(bytes))
    }

    func testTextJoinsArgumentsAndFallsBackToPath() {
        let withArguments = ProcessCommandLine(executablePath: "/bin/sleep", arguments: ["sleep", "30"])
        XCTAssertEqual(withArguments.text, "sleep 30")
        XCTAssertEqual(withArguments.executableName, "sleep")
        let pathOnly = ProcessCommandLine(executablePath: "/bin/sleep", arguments: [])
        XCTAssertEqual(pathOnly.text, "/bin/sleep")
    }
}
