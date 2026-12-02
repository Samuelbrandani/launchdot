import XCTest
@testable import LaunchdotCore

final class BuildProgressTests: XCTestCase {
    func testNoStepsStartsAtTheFloor() {
        XCTAssertEqual(BuildProgress.fraction(steps: 0), BuildProgress.startFraction, accuracy: 0.0001)
    }

    func testFractionNeverDecreases() {
        var previous = 0.0
        for steps in 0...40 {
            let fraction = BuildProgress.fraction(steps: steps)
            XCTAssertGreaterThanOrEqual(fraction, previous)
            previous = fraction
        }
    }

    func testFractionStaysBelowTheCeiling() {
        XCTAssertLessThan(BuildProgress.fraction(steps: 1_000), BuildProgress.ceiling)
    }

    func testFractionMovesInQuanta() {
        for steps in 0...20 {
            let quanta = BuildProgress.fraction(steps: steps) / BuildProgress.quantum
            XCTAssertEqual(quanta, quanta.rounded(), accuracy: 0.0001)
        }
    }

    func testNegativeStepsClampToZero() {
        XCTAssertEqual(BuildProgress.fraction(steps: -3), BuildProgress.fraction(steps: 0))
    }
}

@MainActor
final class RunSessionProgressTests: XCTestCase {
    private func makeSession() -> RunSession {
        RunSession(
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator),
            handle: FakeRunHandle()
        )
    }

    func testStartingHasNoKnownProgress() {
        XCTAssertNil(makeSession().buildProgress)
    }

    func testEachProgressEventWhileBuildingAdvances() throws {
        let session = makeSession()
        session.apply(.progress("Launching lib/main.dart"))
        let first = try XCTUnwrap(session.buildProgress)
        session.apply(.progress("Running Gradle task 'assembleDebug'"))
        session.apply(.progress("Installing build/app/outputs/flutter-apk/app-debug.apk"))
        let later = try XCTUnwrap(session.buildProgress)
        XCTAssertEqual(first, BuildProgress.fraction(steps: 1))
        XCTAssertGreaterThan(later, first)
    }

    func testStartedClearsProgress() {
        let session = makeSession()
        session.apply(.progress("Launching lib/main.dart"))
        session.apply(.started(url: nil))
        XCTAssertNil(session.buildProgress)
        XCTAssertEqual(session.progressSteps, 0)
    }

    func testProgressWhileRunningIsNotCounted() {
        let session = makeSession()
        session.apply(.started(url: nil))
        session.apply(.progress("Performing hot reload"))
        XCTAssertEqual(session.progressSteps, 0)
        XCTAssertNil(session.buildProgress)
    }
}
