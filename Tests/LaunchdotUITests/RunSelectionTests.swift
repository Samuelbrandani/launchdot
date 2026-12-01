import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class RunSelectionTests: XCTestCase {
    private let alpha = RunProjectOption(
        project: Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha")),
        targets: [Target(name: "dev"), Target(name: "prod")]
    )
    private let beta = RunProjectOption(
        project: Project(name: "beta", root: URL(fileURLWithPath: "/tmp/beta")),
        targets: [Target(name: "stage"), Target(name: "prod")]
    )
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    private func reconcile(_ current: RunSelection, remembered: RememberedChoice? = nil) -> RunSelection {
        RunSelection.reconcile(current, projects: [alpha, beta], devices: [iPhone, chrome], remembered: { _ in remembered })
    }

    func testEmptyListsGiveAnEmptySelection() {
        let selection = RunSelection.reconcile(RunSelection(), projects: [], devices: [], remembered: { _ in nil })
        XCTAssertEqual(selection, RunSelection())
        XCTAssertNil(selection.resolve(projects: [], devices: []))
    }

    func testPicksTheFirstOptionsByDefault() {
        XCTAssertEqual(
            reconcile(RunSelection()),
            RunSelection(projectID: "/tmp/alpha", targetName: "dev", deviceID: "sim-1")
        )
    }

    func testKeepsAValidCurrentSelection() {
        let current = RunSelection(projectID: "/tmp/beta", targetName: "prod", deviceID: "chrome")
        XCTAssertEqual(reconcile(current), current)
    }

    func testRestoresTheRememberedChoiceWhenTheTargetIsUnset() {
        let current = RunSelection(projectID: "/tmp/beta", targetName: nil, deviceID: "sim-1")
        let result = reconcile(current, remembered: RememberedChoice(targetName: "prod", deviceID: "chrome"))
        XCTAssertEqual(result.targetName, "prod")
        XCTAssertEqual(result.deviceID, "sim-1")
    }

    func testDropsATargetThatDoesNotExistInTheNewProject() {
        let current = RunSelection(projectID: "/tmp/beta", targetName: "dev", deviceID: "sim-1")
        XCTAssertEqual(reconcile(current).targetName, "stage")
    }

    func testRememberedDeviceThatIsGoneFallsBackToTheFirstDevice() {
        let current = RunSelection(projectID: "/tmp/alpha", targetName: nil, deviceID: nil)
        let result = reconcile(current, remembered: RememberedChoice(targetName: "dev", deviceID: "unplugged"))
        XCTAssertEqual(result.deviceID, "sim-1")
    }

    func testUnknownProjectFallsBackToTheFirstProject() {
        XCTAssertEqual(reconcile(RunSelection(projectID: "/tmp/gone")).projectID, "/tmp/alpha")
    }

    func testResolveReturnsTheChosenObjects() {
        let selection = RunSelection(projectID: "/tmp/beta", targetName: "prod", deviceID: "chrome")
        let choice = selection.resolve(projects: [alpha, beta], devices: [iPhone, chrome])
        XCTAssertEqual(choice?.project.name, "beta")
        XCTAssertEqual(choice?.target.name, "prod")
        XCTAssertEqual(choice?.device.id, "chrome")
    }
}
