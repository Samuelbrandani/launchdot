import XCTest
@testable import LaunchdotCore

final class ControlServerTests: XCTestCase {
    private let sampleProject = ProjectSummary(
        id: "/work/demo", name: "demo", root: "/work/demo", workingDirectory: nil,
        provider: .flutter, source: .detected, targets: ["default"]
    )

    private func makeDirectory() throws -> ShortTempDirectory {
        let directory = try ShortTempDirectory()
        addTeardownBlock { directory.remove() }
        return directory
    }

    private func leaveStaleSocket(at url: URL) throws {
        let descriptor = try SocketFactory.makeStreamSocket()
        let address = try SocketAddress.make(path: url.path)
        let result = SocketAddress.withSockaddr(address) { Darwin.bind(descriptor, $0, $1) }
        XCTAssertEqual(result, 0)
        Darwin.close(descriptor)
    }

    func testRoundTripOverTheSocket() async throws {
        let directory = try makeDirectory()
        let project = sampleProject
        let handler = FakeControlHandler { _ in .projects([project]) }
        let server = ControlServer(socketURL: directory.socketURL, handler: handler)
        try await server.start()
        let response = try await ControlClient(socketURL: directory.socketURL).send(.listProjects)
        await server.stop()
        XCTAssertEqual(response, .projects([sampleProject]))
        XCTAssertEqual(handler.requests, [.listProjects])
    }

    func testSocketFileHasOwnerOnlyPermissions() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.socketURL.path)
        await server.stop()
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }

    func testDirectoryHasOwnerOnlyPermissions() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.url.path)
        await server.stop()
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o700)
    }

    func testStaleSocketFileIsReplaced() async throws {
        let directory = try makeDirectory()
        try leaveStaleSocket(at: directory.socketURL)
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let response = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
        await server.stop()
        XCTAssertEqual(response, .sessions([]))
    }

    func testSecondServerOnTheSamePathThrowsAlreadyRunning() async throws {
        let directory = try makeDirectory()
        let first = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await first.start()
        let second = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        do {
            try await second.start()
            XCTFail("Expected alreadyRunning")
        } catch {
            XCTAssertEqual(error as? SocketError, .alreadyRunning)
        }
        let response = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
        await first.stop()
        XCTAssertEqual(response, .sessions([]))
    }

    func testRegularFileAtThePathIsNotRemoved() async throws {
        let directory = try makeDirectory()
        FileManager.default.createFile(atPath: directory.socketURL.path, contents: Data("keep".utf8))
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        do {
            try await server.start()
            XCTFail("Expected pathOccupied")
        } catch {
            XCTAssertEqual(error as? SocketError, .pathOccupied(directory.socketURL.path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.socketURL.path))
    }

    func testStopRemovesTheSocketFile() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        await server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.socketURL.path))
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected appNotRunning")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .appNotRunning)
        }
    }

    func testClientReportsAppNotRunningWhenThereIsNoSocket() async throws {
        let directory = try makeDirectory()
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected appNotRunning")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .appNotRunning)
        }
    }

    func testClientReportsAppNotRunningForAStaleSocket() async throws {
        let directory = try makeDirectory()
        try leaveStaleSocket(at: directory.socketURL)
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected appNotRunning")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .appNotRunning)
        }
    }

    func testMalformedLineGetsInvalidRequestFailure() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let connection = try SocketConnection.connect(to: directory.socketURL.path, receiveTimeoutSeconds: 5)
        defer { connection.close() }
        try await connection.write("not json\n")
        let reply = try await connection.readLine()
        await server.stop()
        let response = try ControlCodec.decode(ControlResponse.self, from: try XCTUnwrap(reply))
        guard case .failure(let error) = response else { return XCTFail("Expected failure") }
        XCTAssertEqual(error.code, .invalidRequest)
    }

    func testOneConnectionServesSeveralRequestsInOrder() async throws {
        let directory = try makeDirectory()
        let handler = FakeControlHandler { request in
            request == .listProjects ? .projects([]) : .devices([])
        }
        let server = ControlServer(socketURL: directory.socketURL, handler: handler)
        try await server.start()
        let connection = try SocketConnection.connect(to: directory.socketURL.path, receiveTimeoutSeconds: 5)
        defer { connection.close() }
        try await connection.write(#"{"command":"list_projects"}"# + "\n" + #"{"command":"list_devices"}"# + "\n")
        let first = try await connection.readLine()
        let second = try await connection.readLine()
        await server.stop()
        XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: try XCTUnwrap(first)), .projects([]))
        XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: try XCTUnwrap(second)), .devices([]))
        XCTAssertEqual(handler.requests, [.listProjects, .listDevices])
    }

    func testSlowRequestsRunConcurrently() async throws {
        let directory = try makeDirectory()
        let counters = LockedValue((active: 0, peak: 0))
        let handler = FakeControlHandler { _ in
            counters.mutate {
                $0.active += 1
                $0.peak = max($0.peak, $0.active)
            }
            try? await Task.sleep(for: .milliseconds(200))
            counters.mutate { $0.active -= 1 }
            return .sessions([])
        }
        let server = ControlServer(socketURL: directory.socketURL, handler: handler)
        try await server.start()
        let client = ControlClient(socketURL: directory.socketURL)
        try await withThrowingTaskGroup(of: ControlResponse.self) { group in
            for _ in 0..<4 {
                group.addTask { try await client.send(.listSessions) }
            }
            for try await _ in group {}
        }
        await server.stop()
        XCTAssertGreaterThanOrEqual(counters.value.peak, 2)
    }

    func testPathLongerThanSockaddrThrows() async {
        let url = URL(fileURLWithPath: "/tmp/" + String(repeating: "a", count: 120))
        let server = ControlServer(socketURL: url, handler: FakeControlHandler())
        do {
            try await server.start()
            XCTFail("Expected pathTooLong")
        } catch {
            XCTAssertEqual(error as? SocketError, .pathTooLong(length: 125, limit: 103))
        }
    }
}
