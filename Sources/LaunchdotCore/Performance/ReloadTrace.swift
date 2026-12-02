public enum ReloadTrace {
    @TaskLocal private static var pending: SignpostToken?

    public static func trace<T>(_ operation: () async throws -> T) async rethrows -> T {
        try await $pending.withValue(Signposts.begin(.reloadRequest), operation: operation)
    }

    static func finishRequest() {
        guard let token = pending else { return }
        Signposts.end(token)
    }
}
