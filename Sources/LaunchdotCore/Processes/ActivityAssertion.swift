import Foundation

public protocol ActivityScheduling: Sendable {
    func begin(options: ProcessInfo.ActivityOptions, reason: String) -> any NSObjectProtocol
    func end(_ token: any NSObjectProtocol)
}

public struct SystemActivityScheduler: ActivityScheduling {
    public init() {}

    public func begin(options: ProcessInfo.ActivityOptions, reason: String) -> any NSObjectProtocol {
        ProcessInfo.processInfo.beginActivity(options: options, reason: reason)
    }

    public func end(_ token: any NSObjectProtocol) {
        ProcessInfo.processInfo.endActivity(token)
    }
}

public final class ActivityAssertion: @unchecked Sendable {
    public static let options = ProcessInfo.ActivityOptions.userInitiated.subtracting(.idleSystemSleepDisabled)
    public static let reason = "Draining output of running sessions"

    private let scheduler: any ActivityScheduling
    private let lock = NSLock()
    private var token: (any NSObjectProtocol)?

    public init(scheduler: any ActivityScheduling = SystemActivityScheduler()) {
        self.scheduler = scheduler
    }

    public var isHeld: Bool {
        lock.withLock { token != nil }
    }

    public func update(hasActiveSessions: Bool) {
        lock.withLock {
            if hasActiveSessions, token == nil {
                token = scheduler.begin(options: Self.options, reason: Self.reason)
            } else if !hasActiveSessions, let held = token {
                scheduler.end(held)
                token = nil
            }
        }
    }
}

public enum ActivityPolicy {
    public static func isActive(_ status: RunStatus) -> Bool {
        switch status {
        case .starting, .building, .running, .reloading: true
        case .stopped, .failed: false
        }
    }

    public static func hasActiveSessions(_ statuses: [RunStatus]) -> Bool {
        statuses.contains(where: isActive)
    }
}
