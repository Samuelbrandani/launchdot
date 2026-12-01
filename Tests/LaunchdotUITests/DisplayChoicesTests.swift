import XCTest
@testable import LaunchdotUI

final class DisplayChoicesTests: XCTestCase {
    func testListsConnectedDisplaysWithResolution() {
        let choices = DisplayChoices.make(
            screens: [DisplayResolverTests.builtIn, DisplayResolverTests.studio],
            placement: .specific(displayUUID: "STUDIO"),
            knownNames: [:]
        )
        XCTAssertEqual(choices.map(\.id), ["BUILTIN", "STUDIO"])
        XCTAssertEqual(choices.last?.label, "Studio Display — 5120×2880")
    }

    func testKeepsTheChosenDisplayVisibleWhenDisconnected() {
        let choices = DisplayChoices.make(
            screens: [DisplayResolverTests.builtIn],
            placement: .specific(displayUUID: "STUDIO"),
            knownNames: ["STUDIO": "Studio Display"]
        )
        XCTAssertEqual(choices.map(\.id), ["BUILTIN", "STUDIO"])
        XCTAssertEqual(choices.last?.label, "Studio Display (not connected)")
    }

    func testDisconnectedDisplayWithUnknownName() {
        let choices = DisplayChoices.make(screens: [], placement: .specific(displayUUID: "GONE"), knownNames: [:])
        XCTAssertEqual(choices.first?.label, "Unknown display (not connected)")
    }
}
