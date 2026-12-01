import XCTest
@testable import LaunchdotUI

final class PresentationMachineTests: XCTestCase {
    private func reduce(_ presentation: DotPresentation, dragging: Bool = false, _ input: PresentationInput) -> PresentationState {
        PresentationMachine.reduce(PresentationState(presentation: presentation, isDragging: dragging), input)
    }

    func testPointerEnteringRestShowsThePill() {
        XCTAssertEqual(reduce(.rest, .pointerEntered).presentation, .pill)
    }

    func testPointerEnteringIsIgnoredWhileDragging() {
        XCTAssertEqual(reduce(.rest, dragging: true, .pointerEntered).presentation, .rest)
    }

    func testPointerEnteringDoesNotShrinkThePanel() {
        XCTAssertEqual(reduce(.panel, .pointerEntered).presentation, .panel)
    }

    func testPointerLeavingThePillRests() {
        XCTAssertEqual(reduce(.pill, .pointerExited).presentation, .rest)
    }

    func testPointerLeavingThePanelKeepsItOpen() {
        XCTAssertEqual(reduce(.panel, .pointerExited).presentation, .panel)
    }

    func testPointerLeavingIsIgnoredWhileDragging() {
        XCTAssertEqual(reduce(.pill, dragging: true, .pointerExited).presentation, .pill)
    }

    func testClickingThePillOpensThePanel() {
        XCTAssertEqual(reduce(.pill, .clicked).presentation, .panel)
    }

    func testClickingTheRestDotOpensThePanel() {
        XCTAssertEqual(reduce(.rest, .clicked).presentation, .panel)
    }

    func testClickIsIgnoredWhileDragging() {
        XCTAssertEqual(reduce(.pill, dragging: true, .clicked).presentation, .pill)
    }

    func testDragCanStartFromPillAndRest() {
        XCTAssertTrue(reduce(.pill, .dragBegan).isDragging)
        XCTAssertTrue(reduce(.rest, .dragBegan).isDragging)
    }

    func testDragCannotStartFromThePanel() {
        XCTAssertFalse(reduce(.panel, .dragBegan).isDragging)
    }

    func testDragEndingOverTheWindowShowsThePill() {
        let state = reduce(.rest, dragging: true, .dragEnded(pointerInside: true))
        XCTAssertEqual(state, PresentationState(presentation: .pill, isDragging: false))
    }

    func testDragEndingAwayFromTheWindowRests() {
        let state = reduce(.pill, dragging: true, .dragEnded(pointerInside: false))
        XCTAssertEqual(state, PresentationState(presentation: .rest, isDragging: false))
    }

    func testDragEndWithoutADragChangesNothing() {
        XCTAssertEqual(reduce(.panel, .dragEnded(pointerInside: true)), PresentationState(presentation: .panel, isDragging: false))
    }

    func testEscapeAndOutsideClickCloseThePanel() {
        XCTAssertEqual(reduce(.panel, .escapePressed).presentation, .rest)
        XCTAssertEqual(reduce(.panel, .panelDismissed).presentation, .rest)
    }

    func testEscapeDoesNothingOutsideThePanel() {
        XCTAssertEqual(reduce(.pill, .escapePressed).presentation, .pill)
    }

    func testOpenRequestedAlwaysOpensThePanelAndClearsDragging() {
        XCTAssertEqual(reduce(.rest, dragging: true, .openRequested), PresentationState(presentation: .panel, isDragging: false))
    }
}
