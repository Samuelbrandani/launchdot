import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class DisplayResolverTests: XCTestCase {
    static let builtIn = ScreenDescriptor(
        uuid: "BUILTIN",
        name: "Built-in Retina Display",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
        isMain: true,
        pixelWidth: 3024,
        pixelHeight: 1964
    )
    static let studio = ScreenDescriptor(
        uuid: "STUDIO",
        name: "Studio Display",
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
        isMain: false,
        pixelWidth: 5120,
        pixelHeight: 2880
    )

    private let both = [DisplayResolverTests.builtIn, DisplayResolverTests.studio]
    private let none = PlacementContext(pointerDisplayUUID: nil, focusedDisplayUUID: nil)

    func testSpecificConnectedDisplay() {
        let resolved = DisplayResolver.resolve(.specific(displayUUID: "STUDIO"), screens: both, context: none)
        XCTAssertEqual(resolved, ResolvedDisplay(screen: Self.studio, requestedUUID: "STUDIO", isFallback: false))
    }

    func testSpecificDisconnectedFallsBackToMain() {
        let resolved = DisplayResolver.resolve(.specific(displayUUID: "STUDIO"), screens: [Self.builtIn], context: none)
        XCTAssertEqual(resolved, ResolvedDisplay(screen: Self.builtIn, requestedUUID: "STUDIO", isFallback: true))
    }

    func testReturnsToChosenDisplayWhenItReconnects() {
        let placement = DisplayPlacement.specific(displayUUID: "STUDIO")
        XCTAssertTrue(DisplayResolver.resolve(placement, screens: [Self.builtIn], context: none)?.isFallback == true)
        XCTAssertEqual(DisplayResolver.resolve(placement, screens: both, context: none)?.screen, Self.studio)
    }

    func testMainPlacementFollowsTheMainDisplay() {
        XCTAssertEqual(DisplayResolver.resolve(.main, screens: both, context: none)?.screen, Self.builtIn)
    }

    func testMainFallsBackToFirstWhenNoneIsFlagged() {
        let unflagged = ScreenDescriptor(uuid: "X", name: "X", frame: .zero, visibleFrame: .zero, isMain: false, pixelWidth: 1, pixelHeight: 1)
        XCTAssertEqual(DisplayResolver.resolve(.main, screens: [unflagged], context: none)?.screen, unflagged)
    }

    func testMouseUsesTheDwellConfirmedDisplay() {
        let context = PlacementContext(pointerDisplayUUID: "STUDIO", focusedDisplayUUID: nil)
        XCTAssertEqual(DisplayResolver.resolve(.mouse, screens: both, context: context)?.screen, Self.studio)
        XCTAssertEqual(DisplayResolver.resolve(.mouse, screens: both, context: none)?.screen, Self.builtIn)
    }

    func testFocusedWindowUsesTheFocusedDisplay() {
        let context = PlacementContext(pointerDisplayUUID: nil, focusedDisplayUUID: "STUDIO")
        XCTAssertEqual(DisplayResolver.resolve(.focusedWindow, screens: both, context: context)?.screen, Self.studio)
    }

    func testNoScreensResolvesToNothing() {
        XCTAssertNil(DisplayResolver.resolve(.main, screens: [], context: none))
    }

    func testScreenContainingPoint() {
        XCTAssertEqual(DisplayResolver.screen(containing: CGPoint(x: 2000, y: 500), in: both), Self.studio)
        XCTAssertNil(DisplayResolver.screen(containing: CGPoint(x: -50, y: 500), in: both))
    }

    func testScreenMostOverlappingRect() {
        let straddling = CGRect(x: 1400, y: 100, width: 500, height: 300)
        XCTAssertEqual(DisplayResolver.screen(mostOverlapping: straddling, in: both), Self.studio)
        XCTAssertNil(DisplayResolver.screen(mostOverlapping: CGRect(x: -900, y: 0, width: 100, height: 100), in: both))
    }

    func testFallbackStatusMessageNamesBothDisplays() {
        let resolved = ResolvedDisplay(screen: Self.builtIn, requestedUUID: "STUDIO", isFallback: true)
        XCTAssertEqual(
            DisplayStatus.message(for: resolved, requestedName: "Studio Display"),
            "Studio Display not connected — showing on Built-in Retina Display"
        )
        XCTAssertEqual(
            DisplayStatus.message(for: resolved, requestedName: nil),
            "Selected display not connected — showing on Built-in Retina Display"
        )
    }

    func testNoStatusMessageWithoutFallback() {
        let resolved = ResolvedDisplay(screen: Self.studio, requestedUUID: "STUDIO", isFallback: false)
        XCTAssertNil(DisplayStatus.message(for: resolved, requestedName: "Studio Display"))
    }

    func testScreenLabels() {
        XCTAssertEqual(Self.builtIn.resolutionLabel, "3024×1964")
        XCTAssertEqual(Self.studio.displayLabel, "Studio Display — 5120×2880")
    }

    func testPlacementModeMapping() {
        XCTAssertEqual(DisplayPlacement.specific(displayUUID: "A").mode, .specific)
        XCTAssertEqual(DisplayPlacement.focusedWindow.mode, .focusedWindow)
        XCTAssertEqual(DisplayPlacement(mode: .specific, specificUUID: "A"), .specific(displayUUID: "A"))
        XCTAssertEqual(DisplayPlacement(mode: .mouse, specificUUID: "A"), .mouse)
        XCTAssertEqual(DisplayPlacement.specific(displayUUID: "A").specificUUID, "A")
        XCTAssertNil(DisplayPlacement.main.specificUUID)
    }

    func testPlacementRoundTripsThroughJSON() throws {
        let original = DisplayPlacement.specific(displayUUID: "STUDIO")
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(DisplayPlacement.self, from: data), original)
    }
}
