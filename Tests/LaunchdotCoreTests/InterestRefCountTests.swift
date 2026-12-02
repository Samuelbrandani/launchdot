import XCTest
@testable import LaunchdotCore

@MainActor
final class InterestRefCountTests: XCTestCase {
    func testFirstAcquireRaisesAndLastReleaseDrops() {
        let counter = InterestRefCount<String>()
        XCTAssertTrue(counter.acquire("sdk"))
        XCTAssertFalse(counter.acquire("sdk"))
        XCTAssertFalse(counter.release("sdk"))
        XCTAssertEqual(counter.count(for: "sdk"), 1)
        XCTAssertTrue(counter.release("sdk"))
        XCTAssertEqual(counter.count(for: "sdk"), 0)
    }

    func testReleaseWithoutAcquireDoesNothing() {
        let counter = InterestRefCount<String>()
        XCTAssertFalse(counter.release("sdk"))
        XCTAssertTrue(counter.acquire("sdk"))
    }

    func testKeysAreCountedIndependently() {
        let counter = InterestRefCount<String>()
        XCTAssertTrue(counter.acquire("a"))
        XCTAssertTrue(counter.acquire("b"))
        XCTAssertTrue(counter.release("a"))
        XCTAssertEqual(counter.count(for: "b"), 1)
    }
}
