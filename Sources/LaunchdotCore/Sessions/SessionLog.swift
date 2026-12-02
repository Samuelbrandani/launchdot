import Observation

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
}
