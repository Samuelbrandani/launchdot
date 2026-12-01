import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class DotLayoutTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func testRestFrameOnRightEdgeAtMiddle() {
        let frame = DotLayout.frame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(frame, CGRect(x: 982, y: 383, width: 18, height: 34))
    }

    func testRestFrameOnLeftEdge() {
        let frame = DotLayout.frame(presentation: .rest, position: DotPosition(edge: .left, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(frame.minX, 0)
        XCTAssertEqual(frame.width, 18)
    }

    func testFrameIsClampedInsideTheVisibleFrame() {
        let top = DotLayout.frame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(top.maxY, 800)
        let bottom = DotLayout.frame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 1), visibleFrame: visible)
        XCTAssertEqual(bottom.minY, 0)
    }

    func testPanelIsClampedAndFlushWithTheEdge() {
        let frame = DotLayout.frame(presentation: .panel, position: DotPosition(edge: .right, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(frame.maxX, 1000)
        XCTAssertEqual(frame.maxY, 800)
        XCTAssertEqual(frame.size, DotLayout.panelSize)
    }

    func testFrameRespectsVisibleFrameOriginAndDock() {
        let withDock = CGRect(x: 0, y: 70, width: 1440, height: 830)
        let frame = DotLayout.frame(presentation: .pill, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: withDock)
        XCTAssertEqual(frame, CGRect(x: 1176, y: 463, width: 264, height: 44))
    }

    func testPanelNeverExceedsASmallDisplay() {
        let small = CGRect(x: 0, y: 0, width: 300, height: 400)
        let frame = DotLayout.frame(presentation: .panel, position: .default, visibleFrame: small)
        XCTAssertLessThanOrEqual(frame.width, 300)
        XCTAssertLessThanOrEqual(frame.height, 400)
        XCTAssertGreaterThanOrEqual(frame.minY, 0)
    }

    func testPointerInLeftHalfSnapsToLeftEdge() {
        let position = DotLayout.position(forPointer: CGPoint(x: 100, y: 400), in: visible)
        XCTAssertEqual(position, DotPosition(edge: .left, verticalFraction: 0.5))
    }

    func testPointerInRightHalfSnapsToRightEdge() {
        XCTAssertEqual(DotLayout.position(forPointer: CGPoint(x: 900, y: 200), in: visible).edge, .right)
    }

    func testPointerNearTopKeepsTheDotFullyVisible() {
        let position = DotLayout.position(forPointer: CGPoint(x: 900, y: 1000), in: visible)
        XCTAssertEqual(position.verticalFraction, 17.0 / 800.0, accuracy: 0.0001)
    }

    func testExpansionOrder() {
        XCTAssertTrue(DotLayout.isExpansion(from: .rest, to: .pill))
        XCTAssertTrue(DotLayout.isExpansion(from: .pill, to: .panel))
        XCTAssertFalse(DotLayout.isExpansion(from: .panel, to: .rest))
        XCTAssertFalse(DotLayout.isExpansion(from: .pill, to: .pill))
    }
}
