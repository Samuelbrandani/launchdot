import Observation

@MainActor
@Observable
public final class SessionLog {
    public static let capacity = 5_000

    public private(set) var lines = RingBuffer<String>(capacity: SessionLog.capacity)

    public init() {}

    func append(_ line: String) {
        lines.append(line)
    }
}
