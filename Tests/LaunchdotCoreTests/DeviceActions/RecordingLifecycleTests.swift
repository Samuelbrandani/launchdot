import XCTest
@testable import LaunchdotCore

final class RecordingLifecycleTests: XCTestCase {
    private let simulator = TestDevices.simulator
    private let emulator = TestDevices.runningEmulator
    private let remotePath = "/sdcard/launchdot-recording.mp4"

    private func makeHarness(_ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) -> RunnerHarness {
        let harness = RunnerHarness(responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    func testRegistryBeginRejectsAnActiveDeviceWithoutStarting() async throws {
        let registry = RecordingRegistry()
        let first = FakeRunningCommand()
        let file = URL(fileURLWithPath: "/tmp/first.mp4")
        try await registry.begin("device") { ActiveRecording(command: first, localFile: file, remoteFile: nil) }
        let starts = LockedValue(0)
        do {
            try await registry.begin("device") {
                starts.mutate { $0 += 1 }
                return ActiveRecording(command: FakeRunningCommand(), localFile: file, remoteFile: nil)
            }
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .alreadyRecording)
        }
        XCTAssertEqual(starts.value, 0)
        let recording = try await registry.end("device")
        XCTAssertTrue(recording.command as? FakeRunningCommand === first)
    }

    func testConcurrentStartsLaunchASingleRecording() async throws {
        let harness = makeHarness()
        let actions = harness.actions
        let device = simulator
        let results = await withTaskGroup(of: Result<DeviceActionResult, DeviceActionError>.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    do {
                        return .success(try await actions.perform(.startRecording, on: device))
                    } catch {
                        return .failure(error as? DeviceActionError ?? .notRecording)
                    }
                }
            }
            var collected: [Result<DeviceActionResult, DeviceActionError>] = []
            for await result in group { collected.append(result) }
            return collected
        }
        let successes = results.filter { if case .success = $0 { return true } else { return false } }
        let rejections = results.filter { $0 == .failure(.alreadyRecording) }
        XCTAssertEqual(successes.count, 1)
        XCTAssertEqual(rejections.count, 7)
        XCTAssertEqual(harness.runner.started.value.count, 1)
    }

    func testShutdownEndsTheActiveRecordingFirst() async throws {
        try await assertEndsRecording(.shutdown, then: ["xcrun simctl shutdown \(simulator.id)"])
    }

    func testWipeEndsTheActiveRecordingFirst() async throws {
        try await assertEndsRecording(.wipe, then: ["xcrun simctl shutdown \(simulator.id)", "xcrun simctl erase \(simulator.id)"])
    }

    func testDeleteEndsTheActiveRecordingFirst() async throws {
        try await assertEndsRecording(.delete, then: ["xcrun simctl shutdown \(simulator.id)", "xcrun simctl delete \(simulator.id)"])
    }

    func testRemoteRecordingFailureTerminatesAndRemovesTheRemoteFile() async throws {
        let harness = makeHarness { invocation in
            invocation.arguments.contains("pull") ? .failure(1, "device offline") : .success()
        }
        let command = FakeRunningCommand(earlyExit: 0)
        let file = harness.file("remote.mp4")
        let remotePath = remotePath
        try await harness.actions.recordings.begin(emulator.id) {
            ActiveRecording(command: command, localFile: file, remoteFile: remotePath)
        }
        do {
            _ = try await harness.actions.finishRecording(on: emulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .commandFailed(tool: .adb, exitCode: 1, message: "device offline"))
        }
        XCTAssertEqual(command.terminateCount.value, 1)
        XCTAssertEqual(harness.runner.commandLines.last, "adb -s \(emulator.id) shell rm \(remotePath)")
        let stillRecording = await harness.actions.recordings.isRecording(emulator.id)
        XCTAssertFalse(stillRecording)
    }

    func testRemoteRecordingSuccessPullsThenRemoves() async throws {
        let harness = makeHarness()
        let command = FakeRunningCommand(earlyExit: 0)
        let file = harness.file("remote.mp4")
        let remotePath = remotePath
        try await harness.actions.recordings.begin(emulator.id) {
            ActiveRecording(command: command, localFile: file, remoteFile: remotePath)
        }
        let result = try await harness.actions.finishRecording(on: emulator)
        XCTAssertEqual(result, file)
        XCTAssertEqual(command.terminateCount.value, 0)
        XCTAssertEqual(harness.runner.commandLines, [
            "adb -s \(emulator.id) shell pkill -2 screenrecord",
            "adb -s \(emulator.id) pull \(remotePath) \(file.path)",
            "adb -s \(emulator.id) shell rm \(remotePath)"
        ])
    }

    private func assertEndsRecording(_ action: DeviceAction, then expected: [String]) async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.startRecording, on: simulator)
        let recordLine = harness.runner.commandLines[0]

        let result = try await harness.actions.perform(action, on: simulator)

        XCTAssertEqual(result, .done)
        XCTAssertEqual(harness.runner.started.value[0].interruptCount.value, 1)
        XCTAssertEqual(harness.runner.commandLines, [recordLine] + expected)
        let stillRecording = await harness.actions.recordings.isRecording(simulator.id)
        XCTAssertFalse(stillRecording)
    }
}
