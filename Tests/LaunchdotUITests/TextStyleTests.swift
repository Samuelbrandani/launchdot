import XCTest
@testable import LaunchdotUI

final class TextStyleTests: XCTestCase {
    func testPanelTitleIsSpaceGroteskBold17() {
        XCTAssertEqual(TextStyle.panelTitle.family, .display)
        XCTAssertEqual(TextStyle.panelTitle.size, 17)
        XCTAssertEqual(TextStyle.panelTitle.weight, .bold)
    }

    func testPillTitleIsInterSemibold15() {
        XCTAssertEqual(TextStyle.pillTitle.family, .interface)
        XCTAssertEqual(TextStyle.pillTitle.size, 15)
        XCTAssertEqual(TextStyle.pillTitle.weight, .semibold)
    }

    func testFieldLabelsAreInter12() {
        XCTAssertEqual(TextStyle.label.family, .interface)
        XCTAssertEqual(TextStyle.label.size, 12)
    }

    func testMetricsAndLogsAreMonospaced() {
        XCTAssertEqual(TextStyle.metric.size, 13)
        XCTAssertEqual(TextStyle.rowMetric.size, 12)
        for style in [TextStyle.metric, .rowMetric, .log] {
            XCTAssertEqual(style.family, .mono)
        }
    }
}
