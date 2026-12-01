import Foundation

public struct DwellTracker: Equatable, Sendable {
    public static let mouseRestDuration: TimeInterval = 1

    public let dwell: TimeInterval
    public private(set) var candidate: String?
    private var since: Date?

    public init(dwell: TimeInterval) {
        self.dwell = dwell
    }

    @discardableResult
    public mutating func observe(_ displayUUID: String, now: Date) -> Bool {
        guard candidate != displayUUID else { return false }
        candidate = displayUUID
        since = now
        return true
    }

    public func confirmed(now: Date) -> String? {
        guard let candidate, let since, now.timeIntervalSince(since) >= dwell else { return nil }
        return candidate
    }
}
