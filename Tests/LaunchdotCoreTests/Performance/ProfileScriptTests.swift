import XCTest

final class ProfileScriptTests: XCTestCase {
    private var workspace: URL!

    override func setUpWithError() throws {
        workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("profile-script-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace.appendingPathComponent(ProfileFixture.appName), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: workspace)
    }

    func testUnknownKindExitsWithUsageBeforeCreatingOutputFolder() throws {
        let result = try run(kind: "bogus", templates: ProfileTemplate.allCases)
        XCTAssertEqual(result.status, ProfileExit.usage.rawValue)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputFolder.path))
    }

    func testEnergyUsesPowerProfilerWhenAvailable() throws {
        let result = try run(kind: ProfileKind.energy.rawValue, templates: ProfileTemplate.allCases)
        XCTAssertEqual(result.status, ProfileExit.success.rawValue)
        XCTAssertEqual(try recordedTemplates(), [ProfileTemplate.powerProfiler.rawValue])
    }

    func testEnergyFallsBackToEnergyLog() throws {
        let result = try run(kind: ProfileKind.energy.rawValue, templates: [.energyLog])
        XCTAssertEqual(result.status, ProfileExit.success.rawValue)
        XCTAssertEqual(try recordedTemplates(), [ProfileTemplate.energyLog.rawValue])
    }

    func testAllRecordsEveryKindOnCurrentToolchain() throws {
        let templates: [ProfileTemplate] = [.timeProfiler, .allocations, .animationHitches, .powerProfiler]
        let result = try run(kind: ProfileKind.all.rawValue, templates: templates)
        XCTAssertEqual(result.status, ProfileExit.success.rawValue)
        XCTAssertEqual(try recordedTemplates(), templates.map(\.rawValue))
    }

    func testMissingTemplateFailsBeforeRecordingOrCreatingOutputFolder() throws {
        let result = try run(kind: ProfileKind.all.rawValue, templates: [.timeProfiler, .allocations])
        XCTAssertEqual(result.status, ProfileExit.missingTemplate.rawValue)
        XCTAssertEqual(try recordedTemplates(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputFolder.path))
    }

    private var outputFolder: URL { workspace.appendingPathComponent("out", isDirectory: true) }
    private var recordLog: URL { workspace.appendingPathComponent("records.log") }

    private func recordedTemplates() throws -> [String] {
        guard FileManager.default.fileExists(atPath: recordLog.path) else { return [] }
        return try String(contentsOf: recordLog, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
    }

    private func run(kind: String, templates: [ProfileTemplate]) throws -> (status: Int32, output: String) {
        let binFolder = workspace.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binFolder, withIntermediateDirectories: true)
        let stub = binFolder.appendingPathComponent("xcrun")
        let listing = templates.map(\.rawValue).joined(separator: "\n")
        let script = """
        #!/bin/bash
        if [[ "$*" == "xctrace list templates" ]]; then
          printf '%s\\n' "== Standard Templates ==" "\(listing.replacingOccurrences(of: "\n", with: "\" \""))"
          exit 0
        fi
        while [[ $# -gt 0 ]]; do
          if [[ "$1" == "--template" ]]; then echo "$2" >> "\(recordLog.path)"; fi
          shift
        done
        """
        try script.write(to: stub, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)

        let process = Process()
        process.executableURL = ProfileFixture.scriptURL()
        process.arguments = [kind, ProfileFixture.appName, "1s"]
        process.currentDirectoryURL = workspace
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(binFolder.path):/usr/bin:/bin"
        environment["PROFILE_OUTPUT_DIR"] = outputFolder.path
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

private enum ProfileKind: String {
    case energy
    case all
}

private enum ProfileTemplate: String, CaseIterable {
    case timeProfiler = "Time Profiler"
    case allocations = "Allocations"
    case animationHitches = "Animation Hitches"
    case powerProfiler = "Power Profiler"
    case energyLog = "Energy Log"
}

private enum ProfileExit: Int32 {
    case success = 0
    case missingTemplate = 1
    case usage = 64
}

private enum ProfileFixture {
    static let appName = "Fake.app"
    private static let repositoryDepthFromSourceFile = 4
    private static let relativePath = "Tools/profile.sh"

    static func scriptURL() -> URL {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<repositoryDepthFromSourceFile {
            root.deleteLastPathComponent()
        }
        return root.appendingPathComponent(relativePath)
    }
}
