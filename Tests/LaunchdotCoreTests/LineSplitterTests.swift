import XCTest
@testable import LaunchdotCore

final class LineSplitterTests: XCTestCase {
    func testSplitsCompleteLines() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("one\ntwo\n".utf8)), ["one", "two"])
    }

    func testKeepsPartialLineUntilNewlineArrives() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("hel".utf8)), [])
        XCTAssertEqual(splitter.append(Data("lo\nwor".utf8)), ["hello"])
        XCTAssertEqual(splitter.append(Data("ld\n".utf8)), ["world"])
    }

    func testStripsCarriageReturn() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("a\r\nb\r\n".utf8)), ["a", "b"])
    }

    func testKeepsEmptyLines() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("a\n\nb\n".utf8)), ["a", "", "b"])
    }

    func testFlushReturnsRemainderOnce() {
        var splitter = LineSplitter()
        _ = splitter.append(Data("tail".utf8))
        XCTAssertEqual(splitter.flush(), ["tail"])
        XCTAssertEqual(splitter.flush(), [])
    }

    func testMultibyteCharacterSplitAcrossChunks() {
        var splitter = LineSplitter()
        let bytes = Array("ação\n".utf8)
        XCTAssertEqual(splitter.append(Data(bytes[0..<2])), [])
        XCTAssertEqual(splitter.append(Data(bytes[2...])), ["ação"])
    }
}
