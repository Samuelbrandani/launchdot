import Foundation

public struct LogTailLine: Equatable, Sendable {
    public let text: String
    public let severity: LogLineSeverity
}

public struct LogTailUpdate: Equatable, Sendable {
    public let replace: Bool
    public let dropFromFront: Int
    public let lines: [LogTailLine]
}

public struct LogTailCursor: Sendable {
    public static let defaultVisibleLimit = 500

    private let visibleLimit: Int
    private var filter = ""
    private var lastTotal = 0
    private var displayedCount = 0
    private var needsReplace = true

    public init(visibleLimit: Int = LogTailCursor.defaultVisibleLimit) {
        self.visibleLimit = visibleLimit
    }

    public static func render(_ lines: [String], filter: String, limit: Int) -> [LogTailLine] {
        let matching = filter.isEmpty ? lines : lines.filter { $0.range(of: filter, options: .caseInsensitive) != nil }
        return matching.suffix(limit).map { LogTailLine(text: $0, severity: LogLineClassifier.severity(of: $0)) }
    }

    public mutating func setFilter(_ text: String) {
        filter = text
        needsReplace = true
    }

    public mutating func reset() {
        lastTotal = 0
        displayedCount = 0
        needsReplace = true
    }

    public mutating func adopt(filter: String, rendered: [LogTailLine], total: Int) -> LogTailUpdate {
        self.filter = filter
        lastTotal = total
        displayedCount = rendered.count
        needsReplace = false
        return LogTailUpdate(replace: true, dropFromFront: 0, lines: rendered)
    }

    public mutating func update(buffer: RingBuffer<String>, total: Int) -> LogTailUpdate? {
        let missedLines = total - lastTotal > buffer.count
        if needsReplace || missedLines || total < lastTotal {
            let rendered = Self.render(buffer.elements, filter: filter, limit: visibleLimit)
            return adopt(filter: filter, rendered: rendered, total: total)
        }
        let delta = total - lastTotal
        guard delta > 0 else { return nil }
        lastTotal = total
        let fresh = Self.render(buffer.suffix(delta), filter: filter, limit: visibleLimit)
        guard !fresh.isEmpty else { return nil }
        displayedCount += fresh.count
        let drop = max(0, displayedCount - visibleLimit)
        displayedCount -= drop
        return LogTailUpdate(replace: false, dropFromFront: drop, lines: fresh)
    }
}
