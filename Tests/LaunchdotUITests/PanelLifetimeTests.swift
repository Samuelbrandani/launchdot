import XCTest
@testable import LaunchdotUI

final class PanelLifetimeTests: XCTestCase {
    func testStartsUnmounted() {
        XCTAssertFalse(PanelLifetime().isMounted)
    }

    func testOpeningMountsAndCancelsAPendingTeardown() {
        var lifetime = PanelLifetime()
        XCTAssertEqual(lifetime.presentationChanged(to: .panel), .cancelTeardown)
        XCTAssertTrue(lifetime.isMounted)
    }

    func testClosingSchedulesTeardownButStaysMounted() {
        var lifetime = PanelLifetime()
        _ = lifetime.presentationChanged(to: .panel)
        XCTAssertEqual(lifetime.presentationChanged(to: .rest), .scheduleTeardown)
        XCTAssertTrue(lifetime.isMounted)
    }

    func testTeardownUnmountsAfterTheDelay() {
        var lifetime = PanelLifetime()
        _ = lifetime.presentationChanged(to: .panel)
        _ = lifetime.presentationChanged(to: .rest)
        lifetime.teardownFired()
        XCTAssertFalse(lifetime.isMounted)
    }

    func testTeardownIsIgnoredWhileThePanelIsOpen() {
        var lifetime = PanelLifetime()
        _ = lifetime.presentationChanged(to: .panel)
        lifetime.teardownFired()
        XCTAssertTrue(lifetime.isMounted)
    }

    func testHoverChangesDoNotScheduleAnything() {
        var lifetime = PanelLifetime()
        XCTAssertEqual(lifetime.presentationChanged(to: .pill), .none)
        XCTAssertEqual(lifetime.presentationChanged(to: .rest), .none)
    }

    func testTeardownDelayIsSixtySeconds() {
        XCTAssertEqual(PanelLifetime.teardownDelay, .seconds(60))
    }
}
