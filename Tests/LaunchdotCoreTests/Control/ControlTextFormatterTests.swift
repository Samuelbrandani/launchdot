import XCTest
@testable import LaunchdotCore

final class ControlTextFormatterTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_010_000)

    private func cells(_ line: String) -> [String] {
        line.components(separatedBy: "  ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func column(_ needle: String, in line: String) -> Int? {
        line.range(of: needle).map { line.distance(from: line.startIndex, to: $0.lowerBound) }
    }

    func testProjectsTable() {
        let projects = [
            ProjectSummary(id: "/work/isa", name: "isa-atende", root: "/work/isa", workingDirectory: "packages/app", provider: .flutter, source: .file, targets: ["dev", "stage"]),
            ProjectSummary(id: "/work/demo", name: "demo", root: "/work/demo", workingDirectory: nil, provider: .flutter, source: .detected, targets: ["default"])
        ]
        let lines = ControlTextFormatter.render(.projects(projects), now: now).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(cells(lines[0]), ["NAME", "PROVIDER", "TARGETS", "ROOT"])
        XCTAssertEqual(cells(lines[1]), ["isa-atende", "flutter", "dev,stage", "/work/isa"])
        XCTAssertEqual(cells(lines[2]), ["demo", "flutter", "default", "/work/demo"])
        XCTAssertEqual(column("PROVIDER", in: lines[0]), column("flutter", in: lines[1]))
        XCTAssertEqual(column("ROOT", in: lines[0]), column("/work/demo", in: lines[2]))
    }

    func testSessionsTable() {
        let running = SessionSummary(
            id: "0a1b2c3d-0000-0000-0000-000000000001", project: "demo", target: "dev", deviceId: "sim-1", deviceName: "iPhone 17",
            state: .running, startedAtEpochSeconds: 1_700_010_000 - 4_320, webURL: nil, lastReloadMilliseconds: 312, failureSummary: nil, isActive: true
        )
        let building = SessionSummary(
            id: "ffee0011-0000-0000-0000-000000000002", project: "isa-atende", target: "field", deviceId: "emu-1", deviceName: "Pixel 8",
            state: .building, startedAtEpochSeconds: 1_700_010_000 - 45, webURL: nil, lastReloadMilliseconds: nil, failureSummary: nil, isActive: false
        )
        let lines = ControlTextFormatter.render(.sessions([running, building]), now: now).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(cells(lines[0]), ["ID", "STATE", "PROJECT", "TARGET", "DEVICE", "UPTIME", "RELOAD"])
        XCTAssertEqual(cells(lines[1]), ["*0a1b2c3d", "running", "demo", "dev", "iPhone 17", "1h 12m", "312ms"])
        XCTAssertEqual(cells(lines[2]), ["ffee0011", "building", "isa-atende", "field", "Pixel 8", "45s", "-"])
        XCTAssertTrue(lines[1].hasPrefix("*0a1b2c3d"))
        XCTAssertTrue(lines[2].hasPrefix(" ffee0011"))
        XCTAssertEqual(column("STATE", in: lines[0]), column("running", in: lines[1]))
        XCTAssertEqual(column("STATE", in: lines[0]), column("building", in: lines[2]))
    }

    func testDevicesTable() {
        let devices = [DeviceSummary(id: "emu-1", name: "Pixel 8", platform: .android, kind: .emulator, state: .available)]
        let lines = ControlTextFormatter.render(.devices(devices), now: now).components(separatedBy: "\n")
        XCTAssertEqual(cells(lines[0]), ["ID", "NAME", "PLATFORM", "KIND", "STATE"])
        XCTAssertEqual(cells(lines[1]), ["emu-1", "Pixel 8", "android", "emulator", "available"])
    }

    func testEmptyListsSayWhatIsMissing() {
        XCTAssertEqual(ControlTextFormatter.render(.sessions([]), now: now), "No sessions.")
        XCTAssertEqual(ControlTextFormatter.render(.projects([]), now: now), "No projects.")
        XCTAssertEqual(ControlTextFormatter.render(.devices([]), now: now), "No devices.")
    }

    func testReloadAndRestartLines() {
        XCTAssertEqual(ControlTextFormatter.render(.reloaded(ReloadSummary(sessionId: "s", kind: .reload, durationMilliseconds: 312)), now: now), "Hot reload in 312 ms")
        XCTAssertEqual(ControlTextFormatter.render(.reloaded(ReloadSummary(sessionId: "s", kind: .restart, durationMilliseconds: 2_100)), now: now), "Hot restart in 2100 ms")
    }

    func testLogFileDoneAndFailure() {
        XCTAssertEqual(ControlTextFormatter.render(.log(LogSummary(sessionId: "s", lines: ["a", "b"], cursor: 2)), now: now), "a\nb")
        XCTAssertEqual(ControlTextFormatter.render(.file(FileSummary(path: "/tmp/x.png")), now: now), "/tmp/x.png")
        XCTAssertEqual(ControlTextFormatter.render(.done(MessageSummary(message: "Booted")), now: now), "Booted")
        XCTAssertEqual(
            ControlTextFormatter.render(.failure(ControlError(.deviceNotFound, "No device matches \"x\". Devices:", details: ["a", "b"])), now: now),
            "error: No device matches \"x\". Devices:\na\nb"
        )
    }

    func testUptimeBoundaries() {
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 0), "0s")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 59), "59s")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 60), "1m")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 3_599), "59m")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 3_600), "1h 0m")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: -5), "0s")
    }
}
