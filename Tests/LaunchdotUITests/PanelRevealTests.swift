import SwiftUI
import XCTest
@testable import LaunchdotUI

final class PanelRevealTests: XCTestCase {
    private let panel = CGRect(origin: .zero, size: DotLayout.panelSize)

    func testClosedRevealIsAPillHeightCircleAtTheScreenEdgeOnTheRight() {
        let frame = PanelReveal.frame(progress: 0, in: panel, edge: .right)
        XCTAssertEqual(frame.size, PanelReveal.originSize)
        XCTAssertEqual(frame.maxX, panel.maxX + DotLayout.panelEdgeGap)
        XCTAssertEqual(frame.midY, panel.midY)
    }

    func testClosedRevealSitsAtTheScreenEdgeOnTheLeft() {
        let frame = PanelReveal.frame(progress: 0, in: panel, edge: .left)
        XCTAssertEqual(frame.minX, panel.minX - DotLayout.panelEdgeGap)
        XCTAssertEqual(frame.midY, panel.midY)
    }

    func testOpenRevealFillsThePanel() {
        XCTAssertEqual(PanelReveal.frame(progress: 1, in: panel, edge: .right), panel)
        XCTAssertEqual(PanelReveal.frame(progress: 1, in: panel, edge: .left), panel)
    }

    func testRevealGrowsMonotonicallyAndStaysCentredOnTheDot() {
        let quarter = PanelReveal.frame(progress: 0.25, in: panel, edge: .right)
        let half = PanelReveal.frame(progress: 0.5, in: panel, edge: .right)
        XCTAssertLessThan(quarter.width, half.width)
        XCTAssertLessThan(quarter.height, half.height)
        XCTAssertEqual(half.midY, panel.midY, accuracy: 0.001)
    }

    func testSpringUndershootNeverProducesANegativeSize() {
        let frame = PanelReveal.frame(progress: -0.2, in: panel, edge: .right)
        XCTAssertGreaterThanOrEqual(frame.width, 0)
        XCTAssertGreaterThanOrEqual(frame.height, 0)
    }

    func testCornerRadiusMorphsFromTheDotRoundnessToThePanelRadius() {
        XCTAssertEqual(PanelReveal.cornerRadius(progress: 0), PanelReveal.originSize.height / 2)
        XCTAssertEqual(PanelReveal.cornerRadius(progress: 1), Radius.panel)
    }

    func testShapeAnimatesThroughProgress() {
        var shape = PanelRevealShape(progress: 0, edge: .right)
        shape.animatableData = 0.5
        XCTAssertEqual(shape.progress, 0.5)
        XCTAssertEqual(shape.path(in: panel).boundingRect.width, PanelReveal.frame(progress: 0.5, in: panel, edge: .right).width, accuracy: 0.5)
    }

    func testReduceMotionShowsTheWholePanelAtOnce() {
        XCTAssertEqual(PanelReveal.progress(isOpen: false, reduceMotion: true), 1)
        XCTAssertEqual(PanelReveal.progress(isOpen: false, reduceMotion: false), 0)
        XCTAssertEqual(PanelReveal.progress(isOpen: true, reduceMotion: false), 1)
    }

    func testSectionsEnterInACascadeAfterTheShapeStartsGrowing() {
        XCTAssertEqual(PanelStagger.delay(forSectionAt: 0, isOpen: true, reduceMotion: false), PanelStagger.firstDelay)
        XCTAssertEqual(PanelStagger.delay(forSectionAt: 2, isOpen: true, reduceMotion: false), PanelStagger.firstDelay + 2 * PanelStagger.step, accuracy: 0.0001)
        XCTAssertLessThan(PanelStagger.delay(forSectionAt: 3, isOpen: true, reduceMotion: false), MotionSpring.panelOpen.token.settlingDuration)
    }

    func testSectionsLeaveTogetherAndReduceMotionNeverCascades() {
        XCTAssertEqual(PanelStagger.delay(forSectionAt: 4, isOpen: false, reduceMotion: false), 0)
        XCTAssertEqual(PanelStagger.delay(forSectionAt: 4, isOpen: true, reduceMotion: true), 0)
        XCTAssertEqual(PanelStagger.offset(isOpen: false, reduceMotion: true), 0)
        XCTAssertEqual(PanelStagger.offset(isOpen: false, reduceMotion: false), PanelStagger.entryOffset)
        XCTAssertEqual(PanelStagger.offset(isOpen: true, reduceMotion: false), 0)
    }
}
