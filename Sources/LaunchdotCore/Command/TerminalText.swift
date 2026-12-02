import Foundation

public enum TerminalText {
    private static let escapeSequences: NSRegularExpression = {
        let controlSequence = "\u{1B}\\[[0-?]*[ -/]*[@-~]"
        let operatingSystemCommand = "\u{1B}\\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\\\)"
        let shortSequence = "\u{1B}[@-_]"
        return try! NSRegularExpression(pattern: "\(controlSequence)|\(operatingSystemCommand)|\(shortSequence)")
    }()

    private static let carriageReturn: Character = "\r"

    public static func clean(_ line: String) -> String {
        let range = NSRange(line.startIndex..., in: line)
        let stripped = escapeSequences.stringByReplacingMatches(in: line, range: range, withTemplate: "")
        guard stripped.contains(carriageReturn) else { return stripped }
        let redrawn = stripped.split(separator: carriageReturn, omittingEmptySubsequences: true).last
        return redrawn.map(String.init) ?? ""
    }
}
