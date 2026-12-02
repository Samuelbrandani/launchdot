import Foundation
import os

public struct SignpostToken: @unchecked Sendable {
    let name: SignpostName
    let state: OSSignpostIntervalState
    let startedAtNanoseconds: UInt64
}

public enum Signposts {
    private static let signposter = OSSignposter(
        subsystem: SignpostSubsystem.identifier,
        category: SignpostSubsystem.category
    )
    private static let recorder = IntervalRecorder()

    public static func begin(_ name: SignpostName) -> SignpostToken {
        let state = signposter.beginInterval(name.staticName, id: signposter.makeSignpostID())
        return SignpostToken(name: name, state: state, startedAtNanoseconds: DispatchTime.now().uptimeNanoseconds)
    }

    public static func end(_ token: SignpostToken) {
        signposter.endInterval(token.name.staticName, token.state)
        recorder.record(token.name, nanoseconds: DispatchTime.now().uptimeNanoseconds &- token.startedAtNanoseconds)
    }

    public static func interval<T>(_ name: SignpostName, _ body: () async throws -> T) async rethrows -> T {
        let token = begin(name)
        defer { end(token) }
        return try await body()
    }

    public static func intervalSync<T>(_ name: SignpostName, _ body: () throws -> T) rethrows -> T {
        let token = begin(name)
        defer { end(token) }
        return try body()
    }

    public static func statistics(_ name: SignpostName) -> IntervalStatistics {
        recorder.statistics(name)
    }

    public static func snapshot() -> [IntervalEntry] {
        recorder.entries()
    }
}
