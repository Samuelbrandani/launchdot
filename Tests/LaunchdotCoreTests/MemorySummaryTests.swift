import XCTest
@testable import LaunchdotCore

final class MemorySummaryTests: XCTestCase {
    private let gigabyte: UInt64 = 1_073_741_824

    private func process(_ id: Int32, _ kind: ManagedProcessKind, gigabytes: Double, owner: UUID? = nil) -> ManagedProcess {
        ManagedProcess(id: id, command: "p\(id)", kind: kind, ownerSessionID: owner, residentBytes: UInt64(gigabytes * Double(gigabyte)))
    }

    func testTotalsFlutterRelatedProcessesOnly() {
        let summary = MemorySummary.make(
            processes: [
                process(1, .flutterTools, gigabytes: 1),
                process(2, .androidEmulator, gigabytes: 3),
                process(3, .other, gigabytes: 9)
            ],
            physicalMemory: 32 * gigabyte,
            warningFraction: 0.5
        )
        XCTAssertEqual(summary.flutterRelatedBytes, 4 * gigabyte)
        XCTAssertNil(summary.warning)
    }

    func testSumsMemoryPerSession() {
        let first = UUID()
        let second = UUID()
        let summary = MemorySummary.make(
            processes: [
                process(1, .flutterRun, gigabytes: 1, owner: first),
                process(2, .flutterTools, gigabytes: 2, owner: first),
                process(3, .flutterTools, gigabytes: 4, owner: second),
                process(4, .dart, gigabytes: 8)
            ],
            physicalMemory: 64 * gigabyte,
            warningFraction: 0.5
        )
        XCTAssertEqual(summary.bytesBySession[first], 3 * gigabyte)
        XCTAssertEqual(summary.bytesBySession[second], 4 * gigabyte)
        XCTAssertEqual(summary.bytesBySession.count, 2)
    }

    func testWarnsStrictlyAboveThreshold() {
        let atLimit = MemorySummary.make(processes: [process(1, .androidEmulator, gigabytes: 8)], physicalMemory: 16 * gigabyte, warningFraction: 0.5)
        XCTAssertNil(atLimit.warning)
        let above = MemorySummary.make(processes: [process(1, .androidEmulator, gigabytes: 8.5)], physicalMemory: 16 * gigabyte, warningFraction: 0.5)
        XCTAssertEqual(above.warning?.limitBytes, 8 * gigabyte)
        XCTAssertEqual(above.warning?.usedBytes, UInt64(8.5 * Double(gigabyte)))
    }

    func testThresholdIsConfigurableAndClamped() {
        let processes = [process(1, .androidEmulator, gigabytes: 4)]
        XCTAssertNotNil(MemorySummary.make(processes: processes, physicalMemory: 16 * gigabyte, warningFraction: 0.2).warning)
        XCTAssertNil(MemorySummary.make(processes: processes, physicalMemory: 16 * gigabyte, warningFraction: 5).warning)
        XCTAssertNotNil(MemorySummary.make(processes: processes, physicalMemory: 16 * gigabyte, warningFraction: -1).warning)
    }

    func testSuggestionsListStrayFirstThenLargest() {
        let session = UUID()
        let summary = MemorySummary.make(
            processes: [
                process(1, .androidEmulator, gigabytes: 6, owner: session),
                process(2, .iosSimulator, gigabytes: 1),
                process(3, .dart, gigabytes: 2),
                process(4, .flutterTools, gigabytes: 0.5),
                process(5, .flutterRun, gigabytes: 0.1)
            ],
            physicalMemory: 8 * gigabyte,
            warningFraction: 0.5
        )
        XCTAssertEqual(summary.warning?.suggestions.map(\.id), [3, 2, 4])
    }

    func testEmptyInput() {
        let summary = MemorySummary.make(processes: [], physicalMemory: 16 * gigabyte, warningFraction: 0.5)
        XCTAssertEqual(summary.flutterRelatedBytes, 0)
        XCTAssertNil(summary.warning)
    }

    func testWarningFractionDefaultsToHalfOfPhysicalMemory() {
        let store = PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        XCTAssertEqual(store.value(for: ProcessPreferences.memoryWarningFraction), 0.5)
    }
}
