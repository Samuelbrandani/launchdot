import Observation
import XCTest
@testable import LaunchdotCore

private actor RecordingDelivery: NotificationDelivering {
    private(set) var delivered: [SessionNotification] = []

    func deliver(_ notification: SessionNotification) async {
        delivered.append(notification)
    }
}

@MainActor
final class SessionNotifierTests: XCTestCase {
    private func makeSession() -> RunSession {
        RunSession(
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator),
            handle: FakeRunHandle()
        )
    }

    func testDeliversEnabledKindWithFailureSummary() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        let session = makeSession()
        let kinds = session.applyBatch([.progress("Building"), .failed("Xcode build failed")])
        notifier.notify(kinds, for: session)
        try await eventually { await delivery.delivered.count == 1 }
        let notification = await delivery.delivered[0]
        XCTAssertEqual(notification.kind, .buildFailed)
        XCTAssertEqual(notification.body, "demo · dev on iPhone 17: Xcode build failed")
    }

    func testBuildFinishedIsSuppressedWhilePanelIsOpen() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        notifier.panelOpen = { true }
        notifier.notify([.buildFinished], for: makeSession())
        try await Task.sleep(for: .milliseconds(100))
        let count = await delivery.delivered.count
        XCTAssertEqual(count, 0)
    }

    func testDisabledKindIsSkippedAndToggleIsReadLive() async throws {
        let delivery = RecordingDelivery()
        var enabled: Set<NotificationKind> = []
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { enabled })
        let session = makeSession()
        notifier.notify([.sessionExited], for: session)
        try await Task.sleep(for: .milliseconds(100))
        var count = await delivery.delivered.count
        XCTAssertEqual(count, 0)
        enabled = [.sessionExited]
        notifier.notify([.sessionExited], for: session)
        try await eventually { await delivery.delivered.count == 1 }
        count = await delivery.delivered.count
        XCTAssertEqual(count, 1)
    }

    func testDeviceDisconnectedIsDelivered() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        notifier.deviceDisconnected(for: makeSession())
        try await eventually { await delivery.delivered.count == 1 }
        let notification = await delivery.delivered[0]
        XCTAssertEqual(notification.title, "Device disconnected")
        XCTAssertEqual(notification.body, "demo · dev on iPhone 17")
    }

    func testDetectorFlagsLiveSessionWhoseDeviceVanished() {
        let phone = Device(id: "a", name: "A", platform: .android, kind: .physical)
        let other = Device(id: "b", name: "B", platform: .android, kind: .physical)
        let session = UUID()
        let live = [LiveDeviceUse(sessionID: session, deviceID: "a")]
        XCTAssertEqual(DeviceDisconnectDetector.disconnectedSessions(previous: [phone, other], current: [other], live: live), [session])
    }

    func testDetectorIgnoresDevicesStillPresentOrNeverSeen() {
        let phone = Device(id: "a", name: "A", platform: .android, kind: .physical)
        let session = UUID()
        let live = [LiveDeviceUse(sessionID: session, deviceID: "a")]
        XCTAssertEqual(DeviceDisconnectDetector.disconnectedSessions(previous: [phone], current: [phone], live: live), [])
        XCTAssertEqual(DeviceDisconnectDetector.disconnectedSessions(previous: [], current: [], live: live), [])
    }

    func testMonitorNotifiesWhenDeviceDisappears() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        let store = SessionStore()
        let phone = Device(id: "a", name: "Pixel", platform: .android, kind: .physical)
        let source = DeviceSource(devices: [phone])
        let session = try await store.start(
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: phone,
            provider: FakeProvider(handles: [FakeRunHandle()])
        )
        let monitor = DeviceDisconnectMonitor(readDevices: { source.devices }, sessions: store, notifier: notifier)
        monitor.start()
        source.devices = []
        try await eventually { await delivery.delivered.count == 1 }
        let notification = await delivery.delivered[0]
        XCTAssertEqual(notification.kind, .deviceDisconnected)
        XCTAssertEqual(notification.sessionID, session.id)
        monitor.stop()
    }
}

@MainActor
@Observable
private final class DeviceSource {
    var devices: [Device]

    init(devices: [Device]) {
        self.devices = devices
    }
}
