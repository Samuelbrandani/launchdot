import XCTest
@testable import LaunchdotCore

final class LogLineClassifierTests: XCTestCase {
    func testErrorLines() {
        for line in ["Error: Unable to find bundle", "E/flutter ( 1234): boom", "BUILD FAILED in 4s", "Unhandled Exception: x", "FATAL EXCEPTION: main"] {
            XCTAssertEqual(LogLineClassifier.severity(of: line), .error, line)
        }
    }

    func testNormalLines() {
        for line in ["Performing hot reload...", "Syncing files to device iPhone 17...", "Running Gradle task 'assembleDebug'...", ""] {
            XCTAssertEqual(LogLineClassifier.severity(of: line), .normal, line)
        }
    }
}
