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
        guard let cursor else {
            return LogWindow(lines: Array(available.suffix(limit)), cursor: totalLineCount)
        }
        let startOffset = min(max(cursor - oldestCursor, 0), available.count)
        let returned = Array(available[startOffset...].prefix(max(limit, 0)))
        return LogWindow(lines: returned, cursor: oldestCursor + startOffset + returned.count)
    }
}
