public enum DotPresentation: Equatable, Sendable {
    case rest
    case pill
    case panel
}

public enum PresentationInput: Equatable, Sendable {
    case pointerEntered
    case pointerExited
    case clicked
    case dragBegan
    case dragEnded(pointerInside: Bool)
    case panelDismissed
    case escapePressed
    case openRequested
}

public struct PresentationState: Equatable, Sendable {
    public var presentation: DotPresentation
    public var isDragging: Bool

    public init(presentation: DotPresentation, isDragging: Bool) {
        self.presentation = presentation
        self.isDragging = isDragging
    }
}

public enum PresentationMachine {
    public static func reduce(_ state: PresentationState, _ input: PresentationInput) -> PresentationState {
        var next = state
        switch input {
        case .pointerEntered:
            if !state.isDragging && state.presentation == .rest {
                next.presentation = .pill
            }
        case .pointerExited:
            if !state.isDragging && state.presentation == .pill {
                next.presentation = .rest
            }
        case .clicked:
            if !state.isDragging && state.presentation != .panel {
                next.presentation = .panel
            }
        case .dragBegan:
            if state.presentation != .panel {
                next.isDragging = true
            }
        case .dragEnded(let pointerInside):
            if state.isDragging {
                next.isDragging = false
                next.presentation = pointerInside ? .pill : .rest
            }
        case .panelDismissed, .escapePressed:
            if state.presentation == .panel {
                next.presentation = .rest
            }
        case .openRequested:
            next.presentation = .panel
            next.isDragging = false
        }
        return next
    }
}
