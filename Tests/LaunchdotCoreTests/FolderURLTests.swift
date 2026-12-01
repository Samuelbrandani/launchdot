import XCTest
@testable import LaunchdotCore

final class FolderURLTests: XCTestCase {
    func testCanonicalFolderResolvesSystemSymlinks() {
        XCTAssertEqual(URL(fileURLWithPath: "/tmp").canonicalFolder.path, "/private/tmp")
    }

    func testCanonicalFolderOfMissingPathKeepsThePath() {
        XCTAssertEqual(URL(fileURLWithPath: "/definitely/not/here").canonicalFolder.path, "/definitely/not/here")
    }

    func testCanonicalFolderIsADirectoryURL() {
        XCTAssertTrue(URL(fileURLWithPath: "/tmp").canonicalFolder.hasDirectoryPath)
    }
}
