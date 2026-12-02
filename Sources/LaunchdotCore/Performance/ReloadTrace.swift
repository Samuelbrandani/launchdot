import Foundation

public enum ReloadTrace {
    @TaskLocal private static var pending: ReloadRequestSpan?

    public static func trace<T>(_ operation: () async throws -> T) async rethrows -> T {
        let span = ReloadRequestSpan(token: Signposts.begin(.reloadRequest))
        defer { span.finish() }
        return try await $pending.withValue(span, operation: operation)
    }

    static func finishRequest() {
        pending?.finish()
    }
}

final class ReloadRequestSpan: @unchecked Sendable {
    private let token: SignpostToken
    private let lock = NSLock()
    private var finished = false

    init(token: SignpostToken) {
        self.token = token
    }

    func finish() {
        let shouldEnd = lock.withLock {
            guard !finished else { return false }
            finished = true
            return true
        }
        if shouldEnd {
            Signposts.end(token)
        }
    }
}
