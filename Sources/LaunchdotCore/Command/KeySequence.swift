public struct KeySequence: Hashable, Sendable {
    private static let controlPrefix: Character = "^"
    private static let controlMask: UInt32 = 0x1F
    private static let controlRange: ClosedRange<UInt32> = 0x40...0x5F
    private static let deleteCharacterMarker: UInt32 = 0x3F
    private static let deleteCharacter: UInt32 = 0x7F

    public let text: String

    public init?(_ notation: String) {
        guard !notation.isEmpty else { return nil }
        text = Self.decode(notation)
    }

    public var bytes: [UInt8] { Array(text.utf8) }

    private static func decode(_ notation: String) -> String {
        let characters = Array(notation)
        guard characters.count == 2,
              characters[0] == controlPrefix,
              characters[1].isASCII,
              let scalar = String(characters[1]).uppercased().unicodeScalars.first
        else { return notation }
        if scalar.value == deleteCharacterMarker {
            return String(UnicodeScalar(deleteCharacter)!)
        }
        guard controlRange.contains(scalar.value) else { return notation }
        return String(UnicodeScalar(scalar.value & controlMask)!)
    }
}
