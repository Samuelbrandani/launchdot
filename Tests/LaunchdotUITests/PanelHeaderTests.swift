import XCTest
@testable import LaunchdotUI

final class PanelHeaderTests: XCTestCase {
    func testTitleIsTheSelectedProject() {
        XCTAssertEqual(PanelHeader.title(projectName: "isa-atende"), "isa-atende")
    }

    func testTitleFallsBackToTheWordmark() {
        XCTAssertEqual(PanelHeader.title(projectName: nil), "launchdot")
        XCTAssertEqual(PanelHeader.title(projectName: ""), "launchdot")
    }

    func testSessionCountReadsLikeTheProductBoard() {
        XCTAssertEqual(PanelHeader.sessionCount(0), "No sessions")
        XCTAssertEqual(PanelHeader.sessionCount(1), "1 session")
        XCTAssertEqual(PanelHeader.sessionCount(2), "2 sessions")
    }
}
