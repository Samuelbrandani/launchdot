public struct DisplayChoice: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
}

public enum DisplayChoices {
    public static func make(screens: [ScreenDescriptor], placement: DisplayPlacement, knownNames: [String: String]) -> [DisplayChoice] {
        var choices = screens.map { DisplayChoice(id: $0.uuid, label: $0.displayLabel) }
        if let chosen = placement.specificUUID, !screens.contains(where: { $0.uuid == chosen }) {
            let name = knownNames[chosen] ?? "Unknown display"
            choices.append(DisplayChoice(id: chosen, label: "\(name) (not connected)"))
        }
        return choices
    }
}
