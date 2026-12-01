import XCTest
@testable import LaunchdotCore

final class ShellEnvironmentCaptureTests: XCTestCase {
    private func fakeShell(_ body: String, in temp: TempDirectory) throws -> String {
        let script = try temp.write("fake-shell.sh", "#!/bin/sh\n\(body)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script.path
    }

    func testParserKeepsEmptyAndMultilineValuesAndDropsNoiseBeforeMarker() {
        let output = Data("banner\nignored=1\u{0}__LAUNCHDOT_ENV_BEGIN__A=1\u{0}B=two words\u{0}MULTI=a\nb\u{0}EMPTY=\u{0}".utf8)
        XCTAssertEqual(
            ShellEnvironmentParser.parse(output),
            ["A": "1", "B": "two words", "MULTI": "a\nb", "EMPTY": ""]
        )
    }

    func testParserKeepsEqualsSignsInsideValues() {
        let output = Data("__LAUNCHDOT_ENV_BEGIN__OPTS=a=b=c\u{0}".utf8)
        XCTAssertEqual(ShellEnvironmentParser.parse(output), ["OPTS": "a=b=c"])
    }

    func testParserReturnsNilWithoutMarker() {
        XCTAssertNil(ShellEnvironmentParser.parse(Data("A=1\u{0}".utf8)))
    }

    func testParserReturnsNilWhenNothingFollowsMarker() {
        XCTAssertNil(ShellEnvironmentParser.parse(Data("__LAUNCHDOT_ENV_BEGIN__".utf8)))
    }

    func testCaptureReadsVariablesAfterRcNoise() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell(
            #"printf 'rc noise\n'; printf '%s' '__LAUNCHDOT_ENV_BEGIN__'; printf 'PATH=/custom/bin\0FOO=bar\0'"#,
            in: temp
        )
        let environment = try await ShellEnvironmentCapture.capture(shell: shell, timeout: .seconds(5))
        XCTAssertEqual(environment, ["PATH": "/custom/bin", "FOO": "bar"])
    }

    func testCaptureTimesOutAndKillsTheShell() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell("trap '' TERM; sleep 30", in: temp)
        let timeout = Duration.milliseconds(300)
        let started = ContinuousClock.now
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: shell, timeout: timeout)
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .timedOut)
        }
        XCTAssertLessThan(ContinuousClock.now - started, timeout + .milliseconds(1500))
    }

    func testZeroTimeoutReportsTimeoutWithoutSignallingOwnProcessGroup() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell("sleep 1", in: temp)
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: shell, timeout: .zero)
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .timedOut)
        }
    }

    func testShellLaunchedAfterTimeoutIsKilledImmediately() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell("trap '' TERM; sleep 30", in: temp)
        let started = ContinuousClock.now
        do {
            _ = try await ShellEnvironmentCapture.capture(
                shell: shell,
                timeout: .milliseconds(50),
                beforeLaunch: { try? await Task.sleep(for: .milliseconds(400)) }
            )
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .timedOut)
        }
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(3))
    }

    func testCaptureWithoutMarkerThrows() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell("echo nothing useful", in: temp)
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: shell, timeout: .seconds(5))
            XCTFail("expected markerMissing")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .markerMissing)
        }
    }

    func testCaptureWithMissingShellThrowsLaunchFailed() async throws {
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: "/nonexistent/shell", timeout: .seconds(5))
            XCTFail("expected launchFailed")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .launchFailed)
        }
    }

    func testCaptureFromRealShellContainsPath() async throws {
        let environment = try await ShellEnvironmentCapture.capture(shell: "/bin/sh", timeout: .seconds(10))
        XCTAssertNotNil(environment["PATH"])
    }
}
