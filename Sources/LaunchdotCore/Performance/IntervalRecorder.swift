import os

final class IntervalRecorder: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: [SignpostName: IntervalStatistics]())

    func record(_ name: SignpostName, nanoseconds: UInt64) {
        storage.withLock { state in
            var entry = state[name] ?? .empty
            entry.count += 1
            entry.totalNanoseconds &+= nanoseconds
            entry.maxNanoseconds = max(entry.maxNanoseconds, nanoseconds)
            state[name] = entry
        }
    }

    func statistics(_ name: SignpostName) -> IntervalStatistics {
        storage.withLock { $0[name] ?? .empty }
    }

    func entries() -> [IntervalEntry] {
        storage.withLock { state in
            SignpostName.allCases.map { IntervalEntry(name: $0, statistics: state[$0] ?? .empty) }
        }
    }
}
