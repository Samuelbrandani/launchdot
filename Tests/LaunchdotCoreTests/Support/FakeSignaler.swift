import Foundation
@testable import LaunchdotCore

final class FakeSignaler: ProcessSignaler, @unchecked Sendable {
    let sent = LockedValue<[String]>([])
    private let alive: LockedValue<Set<Int32>>
    private let ignoresTerminate: Bool

    init(alive: Set<Int32>, ignoresTerminate: Bool = false) {
        self.alive = LockedValue(alive)
        self.ignoresTerminate = ignoresTerminate
    }

    func send(_ signal: ProcessSignal, to pid: Int32) -> Bool {
        sent.mutate { $0.append("\(signal)-\(pid)") }
        guard alive.value.contains(pid) else { return false }
        if signal == .kill || !ignoresTerminate {
            alive.mutate { $0.remove(pid) }
        }
        return true
    }

    func isAlive(_ pid: Int32) -> Bool {
        alive.value.contains(pid)
    }
}
