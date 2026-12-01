import XCTest
@testable import LaunchdotCore

final class EnvironmentStoreTests: XCTestCase {
    private let first = ["PATH": "/first/bin"]
    private let second = ["PATH": "/second/bin"]

    private func makeStore(
        _ temp: TempDirectory,
        variables: [String: String],
        calls: LockedValue<Int>,
        delay: Duration = .zero,
        fails: Bool = false
    ) throws -> EnvironmentStore {
        try temp.makeDirectory("home")
        return EnvironmentStore(
            cacheURL: temp.path("cache/environment.json"),
            home: temp.path("home"),
            shell: "/bin/zsh",
            timeout: .seconds(10),
            baseEnvironment: ["PATH": "/usr/bin"],
            capturer: { _, _ in
                calls.mutate { $0 += 1 }
                if delay > .zero { try await Task.sleep(for: delay) }
                if fails { throw ShellCaptureError.timedOut }
                return variables
            }
        )
    }

    func testFirstCurrentCapturesAndPersists() async throws {
        let temp = try TempDirectory()
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls)

        let environment = await store.current()

        XCTAssertEqual(environment, first)
        XCTAssertEqual(calls.value, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path("cache/environment.json").path))
        let duration = await store.lastCaptureDuration
        XCTAssertNotNil(duration)
    }

    func testSecondStoreUsesDiskCacheWithoutCapturing() async throws {
        let temp = try TempDirectory()
        _ = await (try makeStore(temp, variables: first, calls: LockedValue(0))).current()

        let calls = LockedValue(0)
        let reader = try makeStore(temp, variables: second, calls: calls)
        let environment = await reader.current()
        try await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(environment, first)
        XCTAssertEqual(calls.value, 0)
    }

    func testChangedRcFileServesCacheThenRefreshesInBackground() async throws {
        let temp = try TempDirectory()
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)
        _ = await (try makeStore(temp, variables: first, calls: LockedValue(0))).current()
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_500)

        let calls = LockedValue(0)
        let reader = try makeStore(temp, variables: second, calls: calls)
        let served = await reader.current()

        XCTAssertEqual(served, first)
        try await eventually { await reader.current() == second }
        XCTAssertEqual(calls.value, 1)
    }

    func testCaptureFailureWithoutCacheServesFallbackAndWritesNoCache() async throws {
        let temp = try TempDirectory()
        let store = try makeStore(temp, variables: first, calls: LockedValue(0), fails: true)

        let environment = await store.current()

        XCTAssertTrue(environment["PATH"]?.contains("/opt/homebrew/bin") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path("cache/environment.json").path))
    }

    func testConcurrentRefreshesShareOneCapture() async throws {
        let temp = try TempDirectory()
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls, delay: .milliseconds(150))

        async let one: Void = store.refresh()
        async let two: Void = store.refresh()
        _ = try await (one, two)

        XCTAssertEqual(calls.value, 1)
    }

    func testRefreshIfStaleCapturesOnlyWhenRcFilesChanged() async throws {
        let temp = try TempDirectory()
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls)
        _ = await store.current()

        await store.refreshIfStale()
        XCTAssertEqual(calls.value, 1)

        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_500)
        await store.refreshIfStale()
        XCTAssertEqual(calls.value, 2)
    }

    func testExplicitRefreshAlwaysCaptures() async throws {
        let temp = try TempDirectory()
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls)
        _ = await store.current()
        try await store.refresh()
        XCTAssertEqual(calls.value, 2)
    }
}
