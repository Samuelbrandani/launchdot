public struct TelemetrySnapshot: Codable, Equatable, Sendable {
    public let footprintBytes: UInt64
    public let cpuMicroseconds: UInt64
    public let interruptWakeups: UInt64
    public let platformIdleWakeups: UInt64
    public let intervals: [IntervalEntry]

    public init(
        footprintBytes: UInt64,
        cpuMicroseconds: UInt64,
        interruptWakeups: UInt64,
        platformIdleWakeups: UInt64,
        intervals: [IntervalEntry]
    ) {
        self.footprintBytes = footprintBytes
        self.cpuMicroseconds = cpuMicroseconds
        self.interruptWakeups = interruptWakeups
        self.platformIdleWakeups = platformIdleWakeups
        self.intervals = intervals
    }

    public func statistics(for name: SignpostName) -> IntervalStatistics {
        intervals.first { $0.name == name }?.statistics ?? .empty
    }
}
