import os

public enum LaunchTrace {
    private static let pending = OSAllocatedUnfairLock<SignpostToken?>(initialState: nil)

    public static func begin() {
        pending.withLock { $0 = Signposts.begin(.launch) }
    }

    public static func finish() {
        pending.withLock { token in
            guard let started = token else { return }
            Signposts.end(started)
            token = nil
        }
    }
}
