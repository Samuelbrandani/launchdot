import Foundation
import os

public enum ShutdownOutcome: Equatable, Sendable {
    case completed
    case timedOut
}

@MainActor
public enum BoundedShutdown {
    public nonisolated static let defaultBudget: Duration = .seconds(3)
    private static let spinSlice: TimeInterval = 0.01
    private static let attosecondsPerSecond: Double = 1_000_000_000_000_000_000

    @discardableResult
    public static func run(budget: Duration = defaultBudget, steps: [@Sendable () async -> Void]) -> ShutdownOutcome {
        let finished = OSAllocatedUnfairLock(initialState: false)
        Task.detached {
            for step in steps {
                await step()
            }
            finished.withLock { $0 = true }
        }
        let deadline = Date().addingTimeInterval(seconds(budget))
        while !finished.withLock({ $0 }), Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(spinSlice))
        }
        return finished.withLock { $0 } ? .completed : .timedOut
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / attosecondsPerSecond
    }
}
