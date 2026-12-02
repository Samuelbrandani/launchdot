import XCTest
@testable import LaunchdotCore

final class RunDeviceListTests: XCTestCase {
    private let flutterApp = Project(name: "app", root: URL(fileURLWithPath: "/tmp/app"))
    private let webApp = Project(name: "web", root: URL(fileURLWithPath: "/tmp/web"), provider: .command)
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let pixel = Device(id: "emulator-5554", name: "Pixel 9", platform: .android, kind: .emulator)

    func testSourceFollowsTheProviderKind() {
        XCTAssertEqual(RunDeviceSource(project: nil), .daemon)
        XCTAssertEqual(RunDeviceSource(project: flutterApp), .daemon)
        XCTAssertEqual(RunDeviceSource(project: webApp), .command(projectID: "/tmp/web"))
    }

    func testDevicesComeFromTheSource() {
        let listed = ["/tmp/web": [pixel]]
        XCTAssertEqual(RunDeviceList.devices(for: .daemon, daemon: [iPhone], command: listed), [iPhone])
        XCTAssertEqual(RunDeviceList.devices(for: .command(projectID: "/tmp/web"), daemon: [iPhone], command: listed), [pixel])
        XCTAssertEqual(RunDeviceList.devices(for: .command(projectID: "/tmp/other"), daemon: [iPhone], command: listed), [])
    }

    func testFetchOnlyForCommandProjectsWhenSelectedOrShown() {
        let web = RunDeviceSource.command(projectID: "/tmp/web")
        XCTAssertFalse(RunDeviceList.shouldFetch(.daemon, previous: web, reason: .selectionChanged))
        XCTAssertFalse(RunDeviceList.shouldFetch(.daemon, previous: .daemon, reason: .pickerShown))
        XCTAssertTrue(RunDeviceList.shouldFetch(web, previous: .daemon, reason: .selectionChanged))
        XCTAssertFalse(RunDeviceList.shouldFetch(web, previous: web, reason: .selectionChanged))
        XCTAssertTrue(RunDeviceList.shouldFetch(web, previous: web, reason: .pickerShown))
    }

    func testDaemonDiscoveryOnlyForFlutterProjects() {
        XCTAssertEqual(RunDeviceList.daemonProject(flutterApp), flutterApp)
        XCTAssertNil(RunDeviceList.daemonProject(webApp))
        XCTAssertNil(RunDeviceList.daemonProject(nil))
    }
}
