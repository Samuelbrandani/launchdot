import Darwin
import XCTest
@testable import LaunchdotCore

final class LibprocTableTests: XCTestCase {
    private func spawnSleep() throws -> Process {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        addTeardownBlock { child.terminate() }
        return child
    }

    private func openSocket(listening: Bool) throws -> UInt16 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        addTeardownBlock { Darwin.close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        if listening {
            XCTAssertEqual(Darwin.listen(descriptor, 1), 0)
        }
        var assigned = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &assigned) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        XCTAssertEqual(named, 0)
        return UInt16(bigEndian: assigned.sin_port)
    }

    func testFindsSpawnedSleepWithItsCommandLine() async throws {
        let child = try spawnSleep()
        let pid = child.processIdentifier
        let table = LibprocTable()
        try await eventually { table.allPIDs().contains(pid) }

        let record = try XCTUnwrap(table.record(for: pid))
        XCTAssertEqual(record.name, "sleep")
        XCTAssertEqual(record.parentPID, getpid())
        XCTAssertEqual(record.userID, getuid())
        XCTAssertGreaterThan(record.residentBytes, 0)
        XCTAssertLessThan(abs(record.startedAt.timeIntervalSinceNow), 30)

        let commandLine = try XCTUnwrap(table.commandLine(for: pid))
        XCTAssertTrue(commandLine.executablePath.hasSuffix("/sleep"))
        XCTAssertEqual(commandLine.arguments.last, "30")
        XCTAssertEqual(commandLine.arguments.count, 2)
        XCTAssertTrue(commandLine.text.hasSuffix("sleep 30") || commandLine.text.hasSuffix("sleep"))
    }

    func testScannerListsSpawnedSleepAsOwnedProcess() async throws {
        let child = try spawnSleep()
        let pid = child.processIdentifier
        let scanner = ProcessScanner()
        let session = UUID()

        let unowned = scanner.scan(includePorts: false)
        XCTAssertNil(unowned.first { $0.id == pid })

        try await eventually { scanner.scan(includePorts: false, sessionRoots: [session: pid]).contains { $0.id == pid } }
        let owned = try XCTUnwrap(scanner.scan(includePorts: false, sessionRoots: [session: pid]).first { $0.id == pid })
        XCTAssertEqual(owned.ownerSessionID, session)
        XCTAssertEqual(owned.kind, .other)
        XCTAssertTrue(owned.command.contains("sleep"))
        XCTAssertTrue(owned.command.hasSuffix("30"))
        XCTAssertGreaterThan(owned.residentBytes, 0)
    }

    func testOwnProcessIsListedWithMemory() throws {
        let table = LibprocTable()
        XCTAssertTrue(table.allPIDs().contains(getpid()))
        XCTAssertGreaterThan(try XCTUnwrap(table.record(for: getpid())).residentBytes, 0)
    }

    func testUnknownPIDYieldsNothing() {
        let table = LibprocTable()
        XCTAssertNil(table.record(for: Int32.max))
        XCTAssertNil(table.commandLine(for: Int32.max))
        XCTAssertEqual(table.listeningPorts(for: Int32.max), [])
    }

    func testListeningPortOfThisProcess() throws {
        let listeningPort = try openSocket(listening: true)
        let boundOnlyPort = try openSocket(listening: false)
        let table = LibprocTable()
        let ports = table.listeningPorts(for: getpid())
        XCTAssertTrue(ports.contains(listeningPort))
        XCTAssertFalse(ports.contains(boundOnlyPort))
    }

    func testScannerFindsProcessListeningOnPort() throws {
        let port = try openSocket(listening: true)
        XCTAssertEqual(ProcessScanner().processListening(on: port), getpid())
    }
}
