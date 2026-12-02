import XCTest
@testable import LaunchdotCore

final class OutputFileNamerTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/Users/dev/Desktop", isDirectory: true)
    private let utc = TimeZone(identifier: "UTC")!

    func testScreenshotName() {
        let namer = OutputFileNamer(timeZone: utc, fileExists: { _ in false })
        let url = namer.fileURL(in: directory, kind: .screenshot, deviceName: "iPhone 16 Pro Max", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.path, "/Users/dev/Desktop/Launchdot-Screenshot-iPhone-16-Pro-Max-20261201-143005.png")
    }

    func testRecordingNameSanitizesPunctuation() {
        let namer = OutputFileNamer(timeZone: utc, fileExists: { _ in false })
        let url = namer.fileURL(in: directory, kind: .recording, deviceName: "iPad Pro 11-inch (M4)", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.lastPathComponent, "Launchdot-Recording-iPad-Pro-11-inch-M4-20261201-143005.mp4")
    }

    func testCollisionAppendsCounter() {
        let taken: Set<String> = [
            "/Users/dev/Desktop/Launchdot-Screenshot-Pixel-8-20261201-143005.png",
            "/Users/dev/Desktop/Launchdot-Screenshot-Pixel-8-20261201-143005-2.png"
        ]
        let namer = OutputFileNamer(timeZone: utc, fileExists: { taken.contains($0) })
        let url = namer.fileURL(in: directory, kind: .screenshot, deviceName: "Pixel 8", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.lastPathComponent, "Launchdot-Screenshot-Pixel-8-20261201-143005-3.png")
    }

    func testTimeZoneIsApplied() {
        let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!
        let namer = OutputFileNamer(timeZone: saoPaulo, fileExists: { _ in false })
        let url = namer.fileURL(in: directory, kind: .screenshot, deviceName: "Pixel", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.lastPathComponent, "Launchdot-Screenshot-Pixel-20261201-113005.png")
    }
}
