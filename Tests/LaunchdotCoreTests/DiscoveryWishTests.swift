import XCTest
@testable import LaunchdotCore

final class DiscoveryWishTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)

    func testOpenPanelWithFlutterProjectWantsItsSDK() {
        let project = Project(name: "app", root: URL(fileURLWithPath: "/work/app", isDirectory: true))
        let wish = DiscoveryWish(panelOpen: true, project: project)
        XCTAssertEqual(wish.sdk(home: home), FlutterSDK(project: project, home: home))
    }

    func testOpenPanelWithCommandProjectWantsNoSDK() {
        let project = Project(name: "api", root: URL(fileURLWithPath: "/work/api", isDirectory: true), provider: .command)
        XCTAssertNil(DiscoveryWish(panelOpen: true, project: project).sdk(home: home))
    }

    func testClosedPanelWantsNoSDK() {
        let project = Project(name: "app", root: URL(fileURLWithPath: "/work/app", isDirectory: true))
        XCTAssertNil(DiscoveryWish(panelOpen: false, project: project).sdk(home: home))
    }

    func testOpenPanelWithoutProjectWantsNoSDK() {
        XCTAssertNil(DiscoveryWish(panelOpen: true, project: nil).sdk(home: home))
    }
}
