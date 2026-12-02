import Observation

public struct LogWindow: Equatable, Sendable {
    public let lines: [String]
    public let cursor: Int
}

@MainActor
@Observable
public final class SessionLog {
    public static let capacity = 5_000

    public private(set) var lines = RingBuffer<String>(capacity: SessionLog.capacity)
    public private(set) var totalLineCount = 0

    public init() {}

    func append(_ line: String) {
        append(contentsOf: [line])
    }

    func append(contentsOf newLines: [String]) {
        guard !newLines.isEmpty else { return }
        lines.append(contentsOf: newLines)
        totalLineCount += newLines.count
    }

    public func window(after cursor: Int?, limit: Int) -> LogWindow {
        let available = lines.elements
        let oldestCursor = totalLineCount - available.count
        let startOffset = cursor.map { min(max($0 - oldestCursor, 0), available.count) } ?? 0
        return LogWindow(lines: Array(available[startOffset...].suffix(limit)), cursor: totalLineCount)
    }
}
