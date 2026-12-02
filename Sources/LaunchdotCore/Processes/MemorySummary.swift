import Foundation

public struct MemoryWarning: Equatable, Sendable {
    public let usedBytes: UInt64
    public let limitBytes: UInt64
    public let suggestions: [ManagedProcess]
}

public struct MemorySummary: Equatable, Sendable {
    public static let suggestionCount = 3

    public let flutterRelatedBytes: UInt64
    public let bytesBySession: [UUID: UInt64]
    public let warning: MemoryWarning?

    public static func make(
        processes: [ManagedProcess],
        physicalMemory: UInt64,
        warningFraction: Double
    ) -> MemorySummary {
        let related = processes.filter { $0.kind.isFlutterRelated }
        let total = related.reduce(UInt64(0)) { $0 + $1.residentBytes }
        var bySession: [UUID: UInt64] = [:]
        for process in processes {
            if let session = process.ownerSessionID {
                bySession[session, default: 0] += process.residentBytes
            }
        }
        let clampedFraction = min(max(warningFraction, 0), 1)
        let limit = UInt64(Double(physicalMemory) * clampedFraction)
        let warning = total > limit
            ? MemoryWarning(usedBytes: total, limitBytes: limit, suggestions: suggestions(from: related))
            : nil
        return MemorySummary(flutterRelatedBytes: total, bytesBySession: bySession, warning: warning)
    }

    private static func suggestions(from related: [ManagedProcess]) -> [ManagedProcess] {
        let ranked = related.sorted { lhs, rhs in
            let lhsStray = lhs.ownerSessionID == nil
            let rhsStray = rhs.ownerSessionID == nil
            if lhsStray != rhsStray {
                return lhsStray
            }
            return lhs.residentBytes != rhs.residentBytes ? lhs.residentBytes > rhs.residentBytes : lhs.id < rhs.id
        }
        return Array(ranked.prefix(suggestionCount))
    }
}
