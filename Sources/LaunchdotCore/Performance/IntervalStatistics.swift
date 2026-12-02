public struct IntervalStatistics: Codable, Equatable, Sendable {
    public static let empty = IntervalStatistics(count: 0, totalNanoseconds: 0, maxNanoseconds: 0)

    public var count: Int
    public var totalNanoseconds: UInt64
    public var maxNanoseconds: UInt64

    public init(count: Int, totalNanoseconds: UInt64, maxNanoseconds: UInt64) {
        self.count = count
        self.totalNanoseconds = totalNanoseconds
        self.maxNanoseconds = maxNanoseconds
    }

    public var meanNanoseconds: Double {
        count == 0 ? 0 : Double(totalNanoseconds) / Double(count)
    }

    public func subtracting(_ earlier: IntervalStatistics) -> IntervalStatistics {
        IntervalStatistics(
            count: count - earlier.count,
            totalNanoseconds: totalNanoseconds &- earlier.totalNanoseconds,
            maxNanoseconds: maxNanoseconds
        )
    }
}

public struct IntervalEntry: Codable, Equatable, Sendable {
    public let name: SignpostName
    public let statistics: IntervalStatistics

    public init(name: SignpostName, statistics: IntervalStatistics) {
        self.name = name
        self.statistics = statistics
    }
}
