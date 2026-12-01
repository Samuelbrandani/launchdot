import XCTest
@testable import LaunchdotCore

final class DeviceCacheStoreTests: XCTestCase {
    private func makeURL(file: String = "devices.json") -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("launchdot-cache-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(file)
    }

    private let snapshot = DeviceCacheSnapshot(
        devices: [Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)],
        emulators: [Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)]
    )

    func testRoundTrip() throws {
        let store = DeviceCacheStore(url: makeURL())
        try store.save(snapshot)
        XCTAssertEqual(store.load(), snapshot)
    }

    func testMissingFileLoadsNothing() {
        XCTAssertNil(DeviceCacheStore(url: makeURL()).load())
    }

    func testCorruptFileLoadsNothing() throws {
        let url = makeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertNil(DeviceCacheStore(url: url).load())
    }

    func testOtherVersionLoadsNothing() throws {
        let url = makeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version":99,"devices":[],"emulators":[]}"#.utf8).write(to: url)
        XCTAssertNil(DeviceCacheStore(url: url).load())
    }

    func testSaveCreatesIntermediateDirectories() throws {
        let url = makeURL()
        try DeviceCacheStore(url: url).save(snapshot)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
}
