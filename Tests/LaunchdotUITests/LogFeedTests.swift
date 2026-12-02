import XCTest
@testable import LaunchdotCore
@testable import LaunchdotUI

@MainActor
private final class DisplayedLines {
    private(set) var texts: [String] = []

    func apply(_ update: LogTailUpdate) {
        if update.replace {
            texts = update.lines.map(\.text)
        } else {
            texts.removeFirst(min(update.dropFromFront, texts.count))
            texts.append(contentsOf: update.lines.map(\.text))
        }
    }
}

@MainActor
final class LogFeedTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("condition not met", file: file, line: line)
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(400))
    }

    private func makeFeed(renderDelay: TimeInterval = 0) -> (LogFeed, DisplayedLines) {
        let display = DisplayedLines()
        let feed = LogFeed(debounce: .zero) { lines, filter, limit in
            if renderDelay > 0 { Thread.sleep(forTimeInterval: renderDelay) }
            return LogTailCursor.render(lines, filter: filter, limit: limit)
        }
        feed.onUpdate = { display.apply($0) }
        return (feed, display)
    }

    func testLinesArrivingDuringFilterRenderAreShownAfterwards() async {
        let log = SessionLog()
        log.append(contentsOf: ["error one", "info one"])
        let (feed, display) = makeFeed(renderDelay: 0.2)
        let running = Task { await feed.run(log: log, filter: "") }
        await waitUntil { display.texts == ["error one", "info one"] }

        feed.changeFilter("error")
        try? await Task.sleep(for: .milliseconds(50))
        log.append(contentsOf: ["error two", "info two"])
        await settle()

        XCTAssertEqual(display.texts, ["error one", "error two"])
        running.cancel()
        await running.value
    }

    func testStaleFilterRenderDoesNotLeakIntoTheNextSession() async {
        let first = SessionLog()
        first.append(contentsOf: ["first error"])
        let second = SessionLog()
        second.append(contentsOf: ["second line"])
        let (feed, display) = makeFeed(renderDelay: 0.2)
        let firstRun = Task { await feed.run(log: first, filter: "") }
        await waitUntil { display.texts == ["first error"] }

        feed.changeFilter("error")
        try? await Task.sleep(for: .milliseconds(50))
        let secondRun = Task { await feed.run(log: second, filter: "") }
        await settle()

        XCTAssertEqual(display.texts, ["second line"])
        firstRun.cancel()
        secondRun.cancel()
        await firstRun.value
        await secondRun.value
    }

    func testEndingThePreviousRunKeepsTheNewSessionFilter() async {
        let first = SessionLog()
        first.append(contentsOf: ["first"])
        let second = SessionLog()
        second.append(contentsOf: ["alpha", "beta"])
        let (feed, display) = makeFeed(renderDelay: 0.1)
        let firstRun = Task { await feed.run(log: first, filter: "") }
        await waitUntil { display.texts == ["first"] }

        let secondRun = Task { await feed.run(log: second, filter: "") }
        await waitUntil { display.texts == ["alpha", "beta"] }
        feed.changeFilter("beta")
        firstRun.cancel()
        await firstRun.value
        await settle()

        XCTAssertEqual(display.texts, ["beta"])
        secondRun.cancel()
        await secondRun.value
    }
}
