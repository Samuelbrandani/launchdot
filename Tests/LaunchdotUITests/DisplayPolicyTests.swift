import XCTest
@testable import LaunchdotUI

final class DisplayPolicyTests: XCTestCase {
    func testDroppingOnAnotherDisplayAsksToAdoptIt() {
        let outcome = DisplayDropPolicy.outcome(placement: .specific(displayUUID: "A"), droppedOn: "B", startedOn: "A")
        XCTAssertEqual(outcome, .askToAdopt(displayUUID: "B"))
    }

    func testDroppingOnTheChosenDisplayKeeps() {
        XCTAssertEqual(DisplayDropPolicy.outcome(placement: .specific(displayUUID: "A"), droppedOn: "A", startedOn: "B"), .keep)
    }

    func testDroppingOnTheDisplayItStartedOnKeeps() {
        XCTAssertEqual(DisplayDropPolicy.outcome(placement: .specific(displayUUID: "A"), droppedOn: "M", startedOn: "M"), .keep)
    }

    func testOtherPlacementsNeverAsk() {
        XCTAssertEqual(DisplayDropPolicy.outcome(placement: .main, droppedOn: "B", startedOn: "A"), .keep)
        XCTAssertEqual(DisplayDropPolicy.outcome(placement: .mouse, droppedOn: "B", startedOn: "A"), .keep)
    }

    func testFirstLaunchChoosesTheMainDisplay() {
        let placement = DisplayBootstrap.initialPlacement(initialized: false, screens: [DisplayResolverTests.studio, DisplayResolverTests.builtIn])
        XCTAssertEqual(placement, .specific(displayUUID: "BUILTIN"))
    }

    func testLaterLaunchesKeepTheStoredPlacement() {
        XCTAssertNil(DisplayBootstrap.initialPlacement(initialized: true, screens: [DisplayResolverTests.builtIn]))
    }

    func testFirstLaunchWithoutScreensDoesNothing() {
        XCTAssertNil(DisplayBootstrap.initialPlacement(initialized: false, screens: []))
    }
}
