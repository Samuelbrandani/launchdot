import XCTest
@testable import LaunchdotCore

final class NotificationLogicTests: XCTestCase {
    func testStartedAfterBuildingIsBuildFinished() {
        XCTAssertEqual(NotificationTrigger.kind(for: .started(url: nil), previousStatus: .building, userRequestedStop: false), .buildFinished)
    }

    func testStartedWhileRunningIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .started(url: nil), previousStatus: .running, userRequestedStop: false))
    }

    func testFailureDuringBuildIsBuildFailed() {
        XCTAssertEqual(NotificationTrigger.kind(for: .failed("x"), previousStatus: .building, userRequestedStop: false), .buildFailed)
        XCTAssertEqual(NotificationTrigger.kind(for: .failed("x"), previousStatus: .starting, userRequestedStop: false), .buildFailed)
    }

    func testFailureWhileRunningIsSessionExited() {
        XCTAssertEqual(NotificationTrigger.kind(for: .failed("x"), previousStatus: .running, userRequestedStop: false), .sessionExited)
    }

    func testSecondFailureIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .failed("x"), previousStatus: .failed, userRequestedStop: false))
    }

    func testUnexpectedExitIsSessionExited() {
        XCTAssertEqual(NotificationTrigger.kind(for: .exited(0), previousStatus: .running, userRequestedStop: false), .sessionExited)
    }

    func testExitAfterFailureIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .exited(1), previousStatus: .failed, userRequestedStop: false))
    }

    func testExitAfterUserStopIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .exited(0), previousStatus: .running, userRequestedStop: true))
    }

    func testLogAndReloadNeverNotify() {
        XCTAssertNil(NotificationTrigger.kind(for: .log("x"), previousStatus: .running, userRequestedStop: false))
        XCTAssertNil(NotificationTrigger.kind(for: .reloaded(.milliseconds(1)), previousStatus: .reloading, userRequestedStop: false))
    }

    func testDisabledKindIsNeverDelivered() {
        XCTAssertFalse(NotificationPolicy.shouldDeliver(.buildFailed, enabled: [.buildFinished], panelOpen: false))
    }

    func testBuildFinishedIsSuppressedWhilePanelIsOpen() {
        XCTAssertFalse(NotificationPolicy.shouldDeliver(.buildFinished, enabled: Set(NotificationKind.allCases), panelOpen: true))
        XCTAssertTrue(NotificationPolicy.shouldDeliver(.buildFinished, enabled: Set(NotificationKind.allCases), panelOpen: false))
    }

    func testOtherKindsIgnorePanelState() {
        for kind in [NotificationKind.buildFailed, .sessionExited, .deviceDisconnected] {
            XCTAssertTrue(NotificationPolicy.shouldDeliver(kind, enabled: Set(NotificationKind.allCases), panelOpen: true))
        }
    }

    func testNotificationTextUsesSessionDescriptionAndDetail() {
        let id = UUID()
        let failed = SessionNotification.make(kind: .buildFailed, sessionID: id, projectName: "demo", targetName: "dev", deviceName: "iPhone 17", detail: "Xcode build failed")
        XCTAssertEqual(failed.title, "Build failed")
        XCTAssertEqual(failed.body, "demo · dev on iPhone 17: Xcode build failed")
        let finished = SessionNotification.make(kind: .buildFinished, sessionID: id, projectName: "demo", targetName: "dev", deviceName: "iPhone 17", detail: nil)
        XCTAssertEqual(finished.title, "Build finished")
        XCTAssertEqual(finished.body, "demo · dev on iPhone 17")
        XCTAssertEqual(finished.identifier, "buildFinished-\(id.uuidString)")
    }
}
