import Foundation

enum SimulatorAppearance: String, Sendable {
    case dark
    case light
}

public struct SimctlClient: Sendable {
    private static let alreadyBootedMarker = "current state: Booted"
    private static let alreadyShutdownMarker = "current state: Shutdown"

    let environment: [String: String]
    let invoker: ToolInvoker

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil) {
        self.environment = environment
        invoker = ToolInvoker(
            runner: runner ?? ProcessCommandRunner(environment: environment),
            locator: locator ?? ToolLocator(environment: environment)
        )
    }

    public func simulators() async throws -> [Simulator] {
        let output = try await simctl("list", "-j", "devices", "available")
        return try SimctlParser.simulators(from: output.standardOutput)
    }

    public func runtimes() async throws -> [SimulatorRuntime] {
        let output = try await simctl("list", "-j", "runtimes", "available")
        return try SimctlParser.runtimes(from: output.standardOutput)
    }

    public func boot(udid: String) async throws {
        try await tolerating(Self.alreadyBootedMarker) {
            try await simctl("boot", udid)
        }
    }

    public func shutdown(udid: String) async throws {
        try await tolerating(Self.alreadyShutdownMarker) {
            try await simctl("shutdown", udid)
        }
    }

    public func erase(udid: String) async throws {
        try await simctl("erase", udid)
    }

    public func delete(udid: String) async throws {
        try await simctl("delete", udid)
    }

    public func create(name: String, deviceTypeIdentifier: String, runtimeIdentifier: String) async throws -> String {
        let output = try await simctl("create", name, deviceTypeIdentifier, runtimeIdentifier)
        let udid = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !udid.isEmpty else { throw DeviceActionError.malformedOutput("simctl create") }
        return udid
    }

    public func screenshot(udid: String, to file: URL) async throws {
        try await simctl("io", udid, "screenshot", "--type=png", file.path)
    }

    public func startRecording(udid: String, to file: URL) throws -> any RunningCommand {
        try invoker.start(.xcrun, ["simctl", "io", udid, "recordVideo", "--codec=h264", "--force", file.path])
    }

    public func openURL(udid: String, url: URL) async throws {
        try await simctl("openurl", udid, url.absoluteString)
    }

    public func setLocation(udid: String, latitude: Double, longitude: Double) async throws {
        let coordinates = "\(CoordinateFormatting.string(latitude)),\(CoordinateFormatting.string(longitude))"
        try await simctl("location", udid, "set", coordinates)
    }

    public func setAppearance(udid: String, dark: Bool) async throws {
        let appearance: SimulatorAppearance = dark ? .dark : .light
        try await simctl("ui", udid, "appearance", appearance.rawValue)
    }

    public func install(udid: String, appPath: String) async throws {
        try await simctl("install", udid, appPath)
    }

    public func launch(udid: String, bundleIdentifier: String) async throws {
        try await simctl("launch", udid, bundleIdentifier)
    }

    public func openSimulatorApp(udid: String) async throws {
        try await invoker.run(.open, ["-a", "Simulator", "--args", "-CurrentDeviceUDID", udid])
    }

    @discardableResult
    private func simctl(_ arguments: String...) async throws -> CommandOutput {
        try await invoker.run(.xcrun, ["simctl"] + arguments)
    }

    private func tolerating(_ marker: String, _ body: () async throws -> CommandOutput) async throws {
        do {
            _ = try await body()
        } catch DeviceActionError.commandFailed(_, _, let message) where message.contains(marker) {
            return
        }
    }
}
