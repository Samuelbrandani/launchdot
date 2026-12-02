import XCTest
@testable import LaunchdotUI

final class SessionRowTextTests: XCTestCase {
    func testTitleIsTheDeviceSoItIsNeverTheTruncatedPart() {
        XCTAssertEqual(SessionRowText.title(deviceName: "sdk gphone64 arm64"), "sdk gphone64 arm64")
    }

    func testSubtitleNamesTheProjectAndTarget() {
        XCTAssertEqual(SessionRowText.subtitle(projectName: "app", targetName: "dev"), "app · dev")
    }
}
