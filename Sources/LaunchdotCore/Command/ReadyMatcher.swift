import Foundation

struct ReadyMatch: Equatable, Sendable {
    let url: URL?
}

struct ReadyMatcher: @unchecked Sendable {
    private let expression: NSRegularExpression

    init(pattern: String) throws {
        expression = try NSRegularExpression(pattern: pattern)
    }

    func match(in line: String) -> ReadyMatch? {
        let range = NSRange(line.startIndex..., in: line)
        guard let result = expression.firstMatch(in: line, range: range) else { return nil }
        guard result.numberOfRanges > 1,
              let captured = Range(result.range(at: 1), in: line)
        else { return ReadyMatch(url: nil) }
        return ReadyMatch(url: URL(string: String(line[captured])))
    }
}
