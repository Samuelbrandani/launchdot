public enum DisplayDropOutcome: Equatable, Sendable {
    case keep
    case askToAdopt(displayUUID: String)
}

public enum DisplayDropPolicy {
    public static func outcome(placement: DisplayPlacement, droppedOn uuid: String, startedOn: String?) -> DisplayDropOutcome {
        guard case .specific(let chosen) = placement else { return .keep }
        guard uuid != chosen, uuid != startedOn else { return .keep }
        return .askToAdopt(displayUUID: uuid)
    }
}

public enum DisplayBootstrap {
    public static func initialPlacement(initialized: Bool, screens: [ScreenDescriptor]) -> DisplayPlacement? {
        guard !initialized, let main = DisplayResolver.mainScreen(in: screens) else { return nil }
        return .specific(displayUUID: main.uuid)
    }
}
