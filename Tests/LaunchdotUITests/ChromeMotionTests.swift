import XCTest
@testable import LaunchdotUI

final class ChromeMotionTests: XCTestCase {
    func testPressShrinksAndBrightensTheControl() {
        let feedback = PressFeedback.resolve(isPressed: true, isHovering: true, reduceMotion: false)
        XCTAssertEqual(feedback, PressFeedback(scale: PressFeedback.pressedScale, brightness: PressFeedback.pressedBrightness))
    }

    func testPressUnderReduceMotionOnlyBrightens() {
        let feedback = PressFeedback.resolve(isPressed: true, isHovering: false, reduceMotion: true)
        XCTAssertEqual(feedback.scale, 1)
        XCTAssertEqual(feedback.brightness, PressFeedback.pressedBrightness)
    }

    func testHoverBrightensSlightly() {
        XCTAssertEqual(
            PressFeedback.resolve(isPressed: false, isHovering: true, reduceMotion: false),
            PressFeedback(scale: 1, brightness: PressFeedback.hoverBrightness)
        )
    }

    func testRestingControlIsUntouched() {
        XCTAssertEqual(PressFeedback.resolve(isPressed: false, isHovering: false, reduceMotion: false), PressFeedback(scale: 1, brightness: 0))
    }

    func testChromeScalesFromTheEdge() {
        XCTAssertEqual(ChromeTransition.kind(for: .rest, reduceMotion: false), .scaleAndFade(ChromeScale.rest))
        XCTAssertEqual(ChromeTransition.kind(for: .pill, reduceMotion: false), .scaleAndFade(ChromeScale.pill))
        XCTAssertEqual(ChromeTransition.hiddenPanelScale(reduceMotion: false), ChromeScale.panel)
        XCTAssertEqual(ChromeTransition.rowKind(reduceMotion: false), .scaleAndFade(ChromeScale.row))
    }

    func testReduceMotionTransitionsOnlyFade() {
        for presentation in [DotPresentation.rest, .pill, .panel] {
            XCTAssertEqual(ChromeTransition.kind(for: presentation, reduceMotion: true), .fade)
        }
        XCTAssertEqual(ChromeTransition.rowKind(reduceMotion: true), .fade)
        XCTAssertEqual(ChromeTransition.hiddenPanelScale(reduceMotion: true), 1)
    }
}
