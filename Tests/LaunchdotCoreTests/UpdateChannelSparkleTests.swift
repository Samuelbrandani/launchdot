import XCTest
@testable import LaunchdotCore

final class UpdateChannelSparkleTests: XCTestCase {
    func testStableAllowsNoExtraSparkleChannels() {
        XCTAssertEqual(UpdateChannel.stable.sparkleChannels, [])
    }

    func testBetaAllowsTheBetaSparkleChannel() {
        XCTAssertEqual(UpdateChannel.beta.sparkleChannels, ["beta"])
    }
}
