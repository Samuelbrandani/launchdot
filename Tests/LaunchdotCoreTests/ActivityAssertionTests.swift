import XCTest
@testable import LaunchdotCore

final class FakeActivityScheduler: ActivityScheduling, @unchecked Sendable {
    let began = LockedValue<[(options: ProcessInfo.ActivityOptions, reason: String)]>([])
    let endedCount = LockedValue(0)

    func begin(options: ProcessInfo.ActivityOptions, reason: String) -> any NSObjectProtocol {
        began.mutate { $0.append((options, reason)) }
        return NSObject()
    }

    func end(_ token: any NSObjectProtocol) {
        endedCount.mutate { $0 += 1 }
    }
}

final class ActivityAssertionTests: XCTestCase {
    func testOptionsAreUserInitiatedWithoutIdleSystemSleepDisabled() {
        let options = ActivityAssertion.options
        XCTAssertTrue(options.contains(.userInitiatedAllowingIdleSystemSleep))
        XCTAssertFalse(options.contains(.idleSystemSleepDisabled))
        XCTAssertFalse(options.contains(.idleDisplaySleepDisabled))
    }

    func testBeginsOnceWhileSessionsAreActive() {
        let scheduler = FakeActivityScheduler()
        let assertion = ActivityAssertion(scheduler: scheduler)
        assertion.update(hasActiveSessions: true)
        assertion.update(hasActiveSessions: true)
        XCTAssertEqual(scheduler.began.value.count, 1)
        XCTAssertEqual(scheduler.began.value.first?.options, ActivityAssertion.options)
        XCTAssertEqual(scheduler.began.value.first?.reason, ActivityAssertion.reason)
        XCTAssertTrue(assertion.isHeld)
        XCTAssertEqual(scheduler.endedCount.value, 0)
    }

    func testEndsWhenSessionsBecomeIdleAndNotBefore() {
        let scheduler = FakeActivityScheduler()
        let assertion = ActivityAssertion(scheduler: scheduler)
        assertion.update(hasActiveSessions: false)
        XCTAssertEqual(scheduler.endedCount.value, 0)
        assertion.update(hasActiveSessions: true)
        assertion.update(hasActiveSessions: false)
        assertion.update(hasActiveSessions: false)
        XCTAssertEqual(scheduler.endedCount.value, 1)
        XCTAssertFalse(assertion.isHeld)
    }

    func testCanBeginAgainAfterEnding() {
        let scheduler = FakeActivityScheduler()
        let assertion = ActivityAssertion(scheduler: scheduler)
        assertion.update(hasActiveSessions: true)
        assertion.update(hasActiveSessions: false)
        assertion.update(hasActiveSessions: true)
        XCTAssertEqual(scheduler.began.value.count, 2)
    }

    func testSystemSchedulerHoldsAndReleasesARealActivity() {
        let assertion = ActivityAssertion()
        assertion.update(hasActiveSessions: true)
        XCTAssertTrue(assertion.isHeld)
        assertion.update(hasActiveSessions: false)
        XCTAssertFalse(assertion.isHeld)
    }

    func testActivePolicyPerStatus() {
        let expected: [RunStatus: Bool] = [
            .starting: true, .building: true, .running: true, .reloading: true,
            .stopped: false, .failed: false
        ]
        for (status, active) in expected {
            XCTAssertEqual(ActivityPolicy.isActive(status), active, "\(status)")
        }
        XCTAssertFalse(ActivityPolicy.hasActiveSessions([]))
        XCTAssertFalse(ActivityPolicy.hasActiveSessions([.stopped, .failed]))
        XCTAssertTrue(ActivityPolicy.hasActiveSessions([.stopped, .building]))
    }
}

@MainActor
final class SessionActivityObserverTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let target = Target(name: "dev")
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    func testAssertionFollowsSessionLifecycle() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let scheduler = FakeActivityScheduler()
        let assertion = ActivityAssertion(scheduler: scheduler)
        let observer = SessionActivityObserver(sessions: store, assertion: assertion)
        observer.start()
        XCTAssertFalse(assertion.isHeld)

        _ = try await store.start(project: project, target: target, device: device, provider: FakeProvider(handles: [handle]))
        try await eventually { assertion.isHeld }

        handle.emit(.started(url: nil))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(assertion.isHeld)
        XCTAssertEqual(scheduler.began.value.count, 1)

        handle.emit(.exited(0))
        try await eventually { !assertion.isHeld }
        XCTAssertEqual(scheduler.endedCount.value, 1)
    }
}
