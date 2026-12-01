public enum PanelLifetimeAction: Equatable, Sendable {
    case none
    case cancelTeardown
    case scheduleTeardown
}

public struct PanelLifetime: Equatable, Sendable {
    public static let teardownDelay: Duration = .seconds(60)

    public private(set) var isMounted = false
    private var presentation = DotPresentation.rest

    public init() {}

    public mutating func presentationChanged(to new: DotPresentation) -> PanelLifetimeAction {
        let previous = presentation
        presentation = new
        if new == .panel {
            isMounted = true
            return .cancelTeardown
        }
        if previous == .panel {
            return .scheduleTeardown
        }
        return .none
    }

    public mutating func teardownFired() {
        guard presentation != .panel else { return }
        isMounted = false
    }
}
