import XCTest
@testable import LaunchdotCore

final class ControlPathsTests: XCTestCase {
    func testSocketLivesInApplicationSupport() {
        let home = URL(fileURLWithPath: "/Users/dev")
        XCTAssertEqual(
            ControlPaths.socketURL(home: home).path,
            "/Users/dev/Library/Application Support/Launchdot/launchdot.sock"
        )
    }

    func testBundleIdentifier() {
        XCTAssertEqual(ControlPaths.appBundleIdentifier, "com.samuelbrandani.launchdot")
    }
}
