import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class DotLayoutTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let withDock = CGRect(x: 0, y: 70, width: 1440, height: 830)

    func testRestSizeComesFromTheThirtyPointDot() {
        XCTAssertEqual(DotLayout.dotDiameter, 30)
        XCTAssertEqual(DotLayout.restSize, CGSize(width: 22, height: 42))
    }

    func testRestFrameOnRightEdgeAtMiddleHasNoShadowRoom() {
        let position = DotPosition(edge: .right, verticalFraction: 0.5)
        let content = DotLayout.contentFrame(presentation: .rest, position: position, visibleFrame: visible)
        XCTAssertEqual(content, CGRect(x: 978, y: 379, width: 22, height: 42))
        XCTAssertEqual(DotLayout.frame(presentation: .rest, position: position, visibleFrame: visible), content)
    }

    func testRestFrameOnLeftEdge() {
        let frame = DotLayout.frame(presentation: .rest, position: DotPosition(edge: .left, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(frame.minX, 0)
        XCTAssertEqual(frame.width, 22)
    }

    func testContentIsClampedInsideTheVisibleFrame() {
        let top = DotLayout.contentFrame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(top.maxY, 800)
        let bottom = DotLayout.contentFrame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 1), visibleFrame: visible)
        XCTAssertEqual(bottom.minY, 0)
    }

    func testPillContentRespectsVisibleFrameOriginAndDock() {
        let content = DotLayout.contentFrame(presentation: .pill, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: withDock)
        XCTAssertEqual(content, CGRect(x: 1068, y: 459, width: 372, height: 52))
    }

    func testPillWindowAddsShadowRoomOnTheInnerSideAndVertically() {
        let frame = DotLayout.frame(presentation: .pill, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: withDock)
        XCTAssertEqual(frame, CGRect(x: 1036, y: 415, width: 404, height: 140))
        XCTAssertEqual(DotLayout.size(for: .pill), CGSize(width: 404, height: 140))
    }

    func testPanelFloatsOneGapAwayFromTheEdge() {
        let content = DotLayout.contentFrame(presentation: .panel, position: DotPosition(edge: .right, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(content.maxX, 976)
        XCTAssertEqual(content.maxY, 800)
        XCTAssertEqual(content.size, DotLayout.panelSize)
        let left = DotLayout.contentFrame(presentation: .panel, position: DotPosition(edge: .left, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(left.minX, 24)
    }

    func testPanelWindowEndsAtTheScreenEdge() {
        let frame = DotLayout.frame(presentation: .panel, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(frame.maxX, 1000)
        XCTAssertEqual(frame.width, 444)
        let left = DotLayout.frame(presentation: .panel, position: DotPosition(edge: .left, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(left.minX, 0)
    }

    func testContentRectSitsInsideTheShadowRoom() {
        XCTAssertEqual(
            DotLayout.contentRect(presentation: .pill, edge: .right, windowSize: DotLayout.size(for: .pill)),
            CGRect(x: 32, y: 44, width: 372, height: 52)
        )
        XCTAssertEqual(
            DotLayout.contentRect(presentation: .panel, edge: .left, windowSize: DotLayout.size(for: .panel)),
            CGRect(x: 24, y: 84, width: 360, height: 520)
        )
        XCTAssertEqual(
            DotLayout.contentRect(presentation: .rest, edge: .right, windowSize: DotLayout.restSize),
            CGRect(origin: .zero, size: DotLayout.restSize)
        )
    }

    func testPanelNeverExceedsASmallDisplay() {
        let small = CGRect(x: 0, y: 0, width: 300, height: 400)
        let content = DotLayout.contentFrame(presentation: .panel, position: .default, visibleFrame: small)
        XCTAssertLessThanOrEqual(content.width, 300 - DotLayout.panelEdgeGap)
        XCTAssertLessThanOrEqual(content.height, 400)
        XCTAssertGreaterThanOrEqual(content.minY, 0)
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
        XCTAssertEqual(position.verticalFraction, 21.0 / 800.0, accuracy: 0.0001)
    }

    func testExpansionOrder() {
        XCTAssertTrue(DotLayout.isExpansion(from: .rest, to: .pill))
        XCTAssertTrue(DotLayout.isExpansion(from: .pill, to: .panel))
        XCTAssertFalse(DotLayout.isExpansion(from: .panel, to: .rest))
        XCTAssertFalse(DotLayout.isExpansion(from: .pill, to: .pill))
    }

    func testShadowRoomIsTheWindowOutsideTheContent() {
        let panel = DotLayout.size(for: .panel)
        XCTAssertTrue(DotLayout.isInShadowRoom(CGPoint(x: 10, y: 300), presentation: .panel, edge: .right, windowSize: panel))
        XCTAssertFalse(DotLayout.isInShadowRoom(CGPoint(x: 240, y: 344), presentation: .panel, edge: .right, windowSize: panel))
        XCTAssertFalse(DotLayout.isInShadowRoom(CGPoint(x: 500, y: 300), presentation: .panel, edge: .right, windowSize: panel))
        XCTAssertFalse(DotLayout.isInShadowRoom(CGPoint(x: 5, y: 5), presentation: .rest, edge: .right, windowSize: DotLayout.restSize))
    }

    func testShrinkWaitsForTheCollapseToSettle() {
        XCTAssertGreaterThanOrEqual(DotLayout.shrinkDelay, MotionSpring.collapse.token.settlingDuration)
        XCTAssertGreaterThanOrEqual(DotLayout.shrinkDelay, MotionSpring.panelClose.token.settlingDuration)
    }
}
