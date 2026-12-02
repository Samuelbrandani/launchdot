import XCTest
@testable import LaunchdotCore

final class ScanSettingsTests: XCTestCase {
    func testClampDepth() {
        XCTAssertEqual(ScanSettings.clampDepth(0), 1)
        XCTAssertEqual(ScanSettings.clampDepth(4), 4)
        XCTAssertEqual(ScanSettings.clampDepth(99), 8)
    }

    func testAddingAppendsNewRoot() {
        let roots = [URL(fileURLWithPath: "/tmp/a")]
        let result = ScanSettings.adding(URL(fileURLWithPath: "/tmp/b"), to: roots)
        XCTAssertEqual(result.map(\.path), ["/tmp/a", "/tmp/b"])
    }

    func testAddingStandardizesAndDeduplicates() {
        let roots = [URL(fileURLWithPath: "/tmp/a")]
        let sameWithTrailingSlash = ScanSettings.adding(URL(fileURLWithPath: "/tmp/a/"), to: roots)
        XCTAssertEqual(sameWithTrailingSlash.map(\.path), ["/tmp/a"])
        let dotted = ScanSettings.adding(URL(fileURLWithPath: "/tmp/x/../b"), to: roots)
        XCTAssertEqual(dotted.map(\.path), ["/tmp/a", "/tmp/b"])
    }

    func testRemovingMatchesByPath() {
        let roots = [URL(fileURLWithPath: "/tmp/a"), URL(fileURLWithPath: "/tmp/b")]
        let result = ScanSettings.removing(URL(fileURLWithPath: "/tmp/a/"), from: roots)
        XCTAssertEqual(result.map(\.path), ["/tmp/b"])
    }
}
