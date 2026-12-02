import Foundation

public enum MemoryFormat {
    private static let bytesPerMegabyte = 1_048_576.0
    private static let megabytesPerGigabyte = 1_024.0

    public static func string(_ bytes: UInt64) -> String {
        let megabytes = Double(bytes) / bytesPerMegabyte
        if megabytes < megabytesPerGigabyte {
            return "\(Int(megabytes.rounded())) MB"
        }
        return String(format: "%.1f GB", megabytes / megabytesPerGigabyte)
    }
}

public enum UptimeFormat {
    public static func string(since start: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 {
            return "\(days)d \(hours % 24)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes % 60)m"
        }
        if minutes > 0 {
            return "\(minutes)m"
        }
        return "\(seconds)s"
    }
}

public struct ProcessGroup: Identifiable, Equatable, Sendable {
    public let ownerSessionID: UUID?
    public let processes: [ManagedProcess]
    public let residentBytes: UInt64

    private static let strayID = "stray"

    public var id: String { ownerSessionID?.uuidString ?? Self.strayID }
}

public enum ProcessGrouping {
    public static func groups(from processes: [ManagedProcess], sessionOrder: [UUID]) -> [ProcessGroup] {
        var groups: [ProcessGroup] = []
        for session in sessionOrder {
            if let group = group(owner: session, in: processes) {
                groups.append(group)
            }
        }
        if let stray = group(owner: nil, in: processes) {
            groups.append(stray)
        }
        return groups
    }

    private static func group(owner: UUID?, in processes: [ManagedProcess]) -> ProcessGroup? {
        let members = processes
            .filter { $0.ownerSessionID == owner }
            .sorted { $0.residentBytes != $1.residentBytes ? $0.residentBytes > $1.residentBytes : $0.id < $1.id }
        guard !members.isEmpty else { return nil }
        return ProcessGroup(
            ownerSessionID: owner,
            processes: members,
            residentBytes: members.reduce(UInt64(0)) { $0 + $1.residentBytes }
        )
    }
}
