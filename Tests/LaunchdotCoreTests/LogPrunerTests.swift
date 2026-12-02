import XCTest
@testable import LaunchdotCore

final class LogPrunerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-prune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    @discardableResult
    private func makeFile(_ path: String, in root: URL, ageDays: Double) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data("x".utf8))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-ageDays * day)], ofItemAtPath: url.path)
        return url
    }

    private let sevenDays = Duration.seconds(7 * 24 * 60 * 60)

    func testRemovesOnlyFilesOlderThanAge() throws {
        let root = try makeRoot()
        let old = try makeFile("demo/old.log", in: root, ageDays: 8)
        let fresh = try makeFile("demo/fresh.log", in: root, ageDays: 6)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
    }

    func testRotatedFilesArePrunedToo() throws {
        let root = try makeRoot()
        let rotated = try makeFile("demo/abc.1.log", in: root, ageDays: 9)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: rotated.path))
    }

    func testIgnoresFilesThatAreNotLogs() throws {
        let root = try makeRoot()
        let notes = try makeFile("demo/notes.txt", in: root, ageDays: 30)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testRemovesEmptiedProjectFolderButKeepsRootAndNonEmptyFolders() throws {
        let root = try makeRoot()
        try makeFile("gone/old.log", in: root, ageDays: 10)
        try makeFile("stays/old.log", in: root, ageDays: 10)
        let fresh = try makeFile("stays/fresh.log", in: root, ageDays: 1)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("gone").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
    }

    func testMissingDirectoryReturnsZero() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-missing-\(UUID().uuidString)")
        XCTAssertEqual(try LogPruner.prune(directory: missing, olderThan: sevenDays, now: now), 0)
    }

    func testSchedulerPruneNowUsesRetention() throws {
        let root = try makeRoot()
        let old = try makeFile("demo/old.log", in: root, ageDays: 8)
        let scheduler = LogPruneScheduler(directory: root)
        XCTAssertEqual(scheduler.pruneNow(now: now), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
    }
}
