import XCTest
@testable import LaunchdotCore

final class SyntheticOutputTests: XCTestCase {
    func testChunksSplitLinesAcrossBoundaries() {
        let chunks = SyntheticFlutterOutput.chunks(totalLines: 1_000, chunkBytes: 100)
        XCTAssertGreaterThan(chunks.count, 10)
        XCTAssertTrue(chunks.dropLast().allSatisfy { $0.count == 100 })
        let joined = chunks.reduce(into: Data()) { $0.append($1) }
        XCTAssertEqual(joined.last, 0x0A)
    }

    func testPipelineCountsEveryLineAndRetainsBoundedHistory() {
        let totalLines = PerfWorkload.historyCapacity * 2
        var pipeline = IngestionPipeline()
        for chunk in SyntheticFlutterOutput.chunks(totalLines: totalLines, chunkBytes: 333) {
            pipeline.consume(chunk)
        }
        pipeline.finish()
        XCTAssertEqual(pipeline.totalLines, totalLines)
        XCTAssertEqual(pipeline.protocolMessages, totalLines / SyntheticFlutterOutput.protocolLineInterval)
        XCTAssertEqual(pipeline.retainedLines, PerfWorkload.historyCapacity)
    }

    func testEveryCorpusLineIsProtocol() {
        for line in SyntheticMachineLines.corpus {
            XCTAssertNotNil(MachineParser.parse(line), line)
        }
    }
}
