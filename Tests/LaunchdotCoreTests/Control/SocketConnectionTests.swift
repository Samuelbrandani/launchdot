import XCTest
@testable import LaunchdotCore

final class SocketConnectionTests: XCTestCase {
    private func makePair(
        readerTimeoutSeconds: Int? = nil,
        readerMaxBytes: Int = ControlLimits.maxMessageBytes
    ) throws -> (reader: SocketConnection, writer: SocketConnection) {
        var descriptors: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0 else {
            throw SocketError.system(operation: .socket, code: errno)
        }
        if let readerTimeoutSeconds {
            try SocketFactory.setReceiveTimeout(descriptors[0], seconds: readerTimeoutSeconds)
        }
        return (
            SocketConnection(descriptor: descriptors[0], maxMessageBytes: readerMaxBytes),
            SocketConnection(descriptor: descriptors[1])
        )
    }

    func testAddressRejectsPathLongerThanSockaddr() {
        XCTAssertThrowsError(try SocketAddress.make(path: "/" + String(repeating: "a", count: 120))) {
            XCTAssertEqual($0 as? SocketError, .pathTooLong(length: 121, limit: 103))
        }
    }

    func testAddressAcceptsShortPath() {
        XCTAssertNoThrow(try SocketAddress.make(path: "/tmp/ld/s.sock"))
    }

    func testReadsLinesAcrossChunks() throws {
        let (reader, writer) = try makePair()
        try writer.writeBlocking("hel")
        try writer.writeBlocking("lo\nwor")
        XCTAssertEqual(try reader.readLineBlocking(), "hello")
        try writer.writeBlocking("ld\n")
        XCTAssertEqual(try reader.readLineBlocking(), "world")
    }

    func testReadsSeveralLinesFromOneChunk() throws {
        let (reader, writer) = try makePair()
        try writer.writeBlocking("one\ntwo\nthree\n")
        XCTAssertEqual(try reader.readLineBlocking(), "one")
        XCTAssertEqual(try reader.readLineBlocking(), "two")
        XCTAssertEqual(try reader.readLineBlocking(), "three")
    }

    func testLargeLineSpansManyReads() async throws {
        let (reader, writer) = try makePair()
        let big = String(repeating: "a", count: 1_048_576)
        let writing = Task { try await writer.write(big + "\n") }
        let received = try await reader.readLine()
        try await writing.value
        XCTAssertEqual(received?.count, 1_048_576)
    }

    func testEndOfStreamReturnsNil() throws {
        let (reader, writer) = try makePair()
        writer.close()
        XCTAssertNil(try reader.readLineBlocking())
    }

    func testTrailingPartialLineIsReturnedAtEndOfStream() throws {
        let (reader, writer) = try makePair()
        try writer.writeBlocking("tail")
        writer.close()
        XCTAssertEqual(try reader.readLineBlocking(), "tail")
        XCTAssertNil(try reader.readLineBlocking())
    }

    func testOversizedMessageThrows() throws {
        let (reader, writer) = try makePair(readerMaxBytes: 16)
        try writer.writeBlocking(String(repeating: "x", count: 100))
        XCTAssertThrowsError(try reader.readLineBlocking()) {
            XCTAssertEqual($0 as? SocketError, .messageTooLarge)
        }
    }

    func testReceiveTimeoutThrows() throws {
        let (reader, _) = try makePair(readerTimeoutSeconds: 1)
        XCTAssertThrowsError(try reader.readLineBlocking()) {
            XCTAssertEqual($0 as? SocketError, .timedOut)
        }
    }

    func testWriteAfterCloseThrows() throws {
        let (_, writer) = try makePair()
        writer.close()
        XCTAssertThrowsError(try writer.writeBlocking("x\n")) {
            XCTAssertEqual($0 as? SocketError, .closed)
        }
    }
}
