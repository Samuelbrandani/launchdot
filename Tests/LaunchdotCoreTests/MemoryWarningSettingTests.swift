import XCTest
@testable import LaunchdotCore

final class MemoryWarningSettingTests: XCTestCase {
    func testPercentFromFractionRoundsAndClamps() {
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: ProcessPreferences.defaultMemoryWarningFraction), 50)
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: 0.333), 33)
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: 0.01), 10)
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: 0.95), 90)
    }

    func testFractionFromPercentClamps() {
        XCTAssertEqual(MemoryWarningSetting.fraction(fromPercent: 25), 0.25, accuracy: 0.000_1)
        XCTAssertEqual(MemoryWarningSetting.fraction(fromPercent: 5), 0.10, accuracy: 0.000_1)
        XCTAssertEqual(MemoryWarningSetting.fraction(fromPercent: 100), 0.90, accuracy: 0.000_1)
    }

    func testRangeAndStep() {
        XCTAssertEqual(MemoryWarningSetting.percentRange, 10...90)
        XCTAssertEqual(MemoryWarningSetting.percentStep, 5)
    }
}
