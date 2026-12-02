import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class PillContentTests: XCTestCase {
    private func session(_ status: RunStatus, reload: Duration? = nil, failure: String? = nil) -> PillSessionInfo {
        PillSessionInfo(targetName: "dev", deviceName: "iPhone 17", status: status, lastReload: reload, failureSummary: failure)
    }

    func testRunningSessionShowsTargetDeviceAndEnablesControls() {
        let content = PillContent.make(session: session(.running), lastRun: nil)
        XCTAssertEqual(content.mode, .session)
        XCTAssertEqual(content.title, "dev · iPhone 17")
        XCTAssertNil(content.reloadText)
        XCTAssertTrue(content.canReload)
        XCTAssertTrue(content.canStop)
        XCTAssertFalse(content.showsRun)
    }

    func testReloadTimeIsShownAfterAReload() {
        let content = PillContent.make(session: session(.running, reload: .milliseconds(312)), lastRun: nil)
        XCTAssertEqual(content.reloadText, "312ms")
    }

    func testBuildingSessionCanBeStoppedButNotReloaded() {
        let content = PillContent.make(session: session(.building), lastRun: nil)
        XCTAssertFalse(content.canReload)
        XCTAssertTrue(content.canStop)
    }

    func testFailedSessionShowsTheFirstErrorLineAndRunAgain() {
        let content = PillContent.make(session: session(.failed, reload: .milliseconds(10), failure: "Gradle build failed\nmore detail"), lastRun: nil)
        XCTAssertEqual(content.title, "Gradle build failed")
        XCTAssertNil(content.reloadText)
        XCTAssertFalse(content.canStop)
        XCTAssertTrue(content.showsRun)
    }

    func testFailedSessionWithoutSummaryHasAGenericTitle() {
        XCTAssertEqual(PillContent.make(session: session(.failed), lastRun: nil).title, "Run failed")
    }

    func testStoppedSessionOffersRunAgain() {
        let content = PillContent.make(session: session(.stopped), lastRun: nil)
        XCTAssertTrue(content.showsRun)
        XCTAssertFalse(content.canStop)
    }

    func testNoSessionShowsLastRunWithPlay() {
        let last = PillLastRunInfo(projectName: "isa-atende", targetName: "dev", deviceName: "iPhone 17")
        let content = PillContent.make(session: nil, lastRun: last)
        XCTAssertEqual(content.mode, .runLast)
        XCTAssertEqual(content.title, "isa-atende · dev · iPhone 17")
        XCTAssertTrue(content.showsRun)
        XCTAssertFalse(content.canReload)
    }

    func testNothingToShowPromptsToOpenThePanel() {
        let content = PillContent.make(session: nil, lastRun: nil)
        XCTAssertEqual(content.mode, .empty)
        XCTAssertEqual(content.title, "Pick a project")
        XCTAssertFalse(content.showsRun)
    }

    func testDurationFormatting() {
        XCTAssertEqual(DurationFormatter.short(.zero), "0ms")
        XCTAssertEqual(DurationFormatter.short(.milliseconds(312)), "312ms")
        XCTAssertEqual(DurationFormatter.short(.milliseconds(1500)), "1.5s")
        XCTAssertEqual(DurationFormatter.short(.seconds(2)), "2.0s")
    }

    func testReloadWithUnknownDurationShowsSent() {
        let content = PillContent.make(session: session(.running, reload: .zero), lastRun: nil)
        XCTAssertEqual(content.reloadText, "sent")
    }

    func testReloadTextDescribesMeasuredDurations() {
        XCTAssertEqual(ReloadText.describe(.zero), ReloadText.sent)
        XCTAssertEqual(ReloadText.describe(.milliseconds(312)), "312ms")
        XCTAssertEqual(ReloadText.describe(.milliseconds(1500)), "1.5s")
    }
}
