import XCTest
@testable import LaunchdotCore

final class SessionLogWriterTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-logs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    func testWritesLinesUnderProjectFolder() async throws {
        let directory = try makeDirectory()
        let id = UUID()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: id, rotateAtBytes: 1_000_000)
        await writer.append(["one", "two"])
        await writer.close()
        XCTAssertEqual(writer.fileURL, directory.appendingPathComponent("demo/\(id.uuidString).log"))
        XCTAssertEqual(try read(writer.fileURL), "one\ntwo\n")
    }

    func testBatchIsOnDiskBeforeClose() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000_000)
        await writer.append(["visible"])
        XCTAssertEqual(try read(writer.fileURL), "visible\n")
        await writer.close()
    }

    func testBatchesAreAppended() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000_000)
        await writer.append(["a"])
        await writer.append(["b", "c"])
        await writer.close()
        XCTAssertEqual(try read(writer.fileURL), "a\nb\nc\n")
    }

    func testBatchLargerThanBufferIsFullyWritten() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 100_000_000)
        let lines = (0..<5_000).map { "line \($0) " + String(repeating: "x", count: 90) }
        await writer.append(lines)
        await writer.close()
        let written = try read(writer.fileURL).split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(written.count, 5_001)
        XCTAssertEqual(String(written[0]).hasPrefix("line 0 "), true)
        XCTAssertEqual(String(written[4_999]).hasPrefix("line 4999 "), true)
    }

    func testRotationMovesFullFileAside() async throws {
        let directory = try makeDirectory()
        let id = UUID()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: id, rotateAtBytes: 20)
        await writer.append(["aaaaaaaaa"])
        await writer.append(["bbbbbbbbb"])
        await writer.append(["ccccccccc"])
        await writer.close()
        let rotated = directory.appendingPathComponent("demo/\(id.uuidString).1.log")
        XCTAssertEqual(try read(rotated), "aaaaaaaaa\nbbbbbbbbb\n")
        XCTAssertEqual(try read(writer.fileURL), "ccccccccc\n")
    }

    func testSecondRotationReplacesPreviousRotatedFile() async throws {
        let directory = try makeDirectory()
        let id = UUID()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: id, rotateAtBytes: 20)
        for line in ["aaaaaaaaa", "bbbbbbbbb", "ccccccccc", "ddddddddd", "eeeeeeeee"] {
            await writer.append([line])
        }
        await writer.close()
        let rotated = directory.appendingPathComponent("demo/\(id.uuidString).1.log")
        XCTAssertEqual(try read(rotated), "ccccccccc\nddddddddd\n")
        XCTAssertEqual(try read(writer.fileURL), "eeeeeeeee\n")
    }

    func testAppendAfterCloseIsIgnored() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000_000)
        await writer.append(["kept"])
        await writer.close()
        await writer.append(["dropped"])
        XCTAssertEqual(try read(writer.fileURL), "kept\n")
    }

    func testUnwritableDirectoryRecordsFailureWithoutThrowing() async {
        let writer = SessionLogWriter(directory: URL(fileURLWithPath: "/dev/null/launchdot"), projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000)
        await writer.append(["lost"])
        let failure = await writer.failure
        XCTAssertNotNil(failure)
    }

    func testProjectNameIsSanitized() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "a/b", sessionID: UUID(), rotateAtBytes: 1_000)
        XCTAssertEqual(writer.fileURL.deletingLastPathComponent().lastPathComponent, "a_b")
    }
}
