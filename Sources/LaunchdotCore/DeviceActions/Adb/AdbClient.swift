import Foundation

public struct AdbClient: Sendable {
    private static let viewAction = "android.intent.action.VIEW"
    private static let launcherCategory = "android.intent.category.LAUNCHER"

    let environment: [String: String]
    let invoker: ToolInvoker

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil) {
        self.environment = environment
        invoker = ToolInvoker(
            runner: runner ?? ProcessCommandRunner(environment: environment),
            locator: locator ?? ToolLocator(environment: environment)
        )
    }

    public func devices() async throws -> [AdbDevice] {
        let output = try await invoker.run(.adb, ["devices", "-l"])
        return AdbParser.devices(from: output.text)
    }

    public func avdName(serial: String) async throws -> String? {
        let output = try await adb(serial, "emu", "avd", "name")
        return AdbParser.avdName(from: output.text)
    }

    public func killEmulator(serial: String) async throws {
        try await adb(serial, "emu", "kill")
    }

    public func screenshot(serial: String, to file: URL) async throws {
        try await invoker.run(.adb, ["-s", serial, "exec-out", "screencap", "-p"], outputFile: file)
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw DeviceActionError.rejected("The device returned an empty screenshot.")
        }
    }

    public func startScreenRecording(serial: String, remotePath: String) throws -> any RunningCommand {
        try invoker.start(.adb, ["-s", serial, "shell", "screenrecord", remotePath])
    }

    public func stopScreenRecording(serial: String) async throws {
        try await invoker.runAllowingFailure(.adb, ["-s", serial, "shell", "pkill", "-2", "screenrecord"])
    }

    public func pull(serial: String, remotePath: String, to file: URL) async throws {
        try await adb(serial, "pull", remotePath, file.path)
    }

    public func remove(serial: String, remotePath: String) async throws {
        try await adb(serial, "shell", "rm", remotePath)
    }

    public func openURL(serial: String, url: URL) async throws {
        let output = try await adb(
            serial, "shell", "am", "start", "-a", Self.viewAction, "-d", ShellQuoting.singleQuoted(url.absoluteString)
        )
        try AdbParser.checkActivityStart(output.text)
    }

    public func setLocation(serial: String, latitude: Double, longitude: Double) async throws {
        try await adb(serial, "emu", "geo", "fix", CoordinateFormatting.string(longitude), CoordinateFormatting.string(latitude))
    }

    public func setNightMode(serial: String, dark: Bool) async throws {
        try await adb(serial, "shell", "cmd", "uimode", "night", dark ? "yes" : "no")
    }

    public func setNetwork(serial: String, enabled: Bool) async throws {
        let verb = enabled ? "enable" : "disable"
        try await adb(serial, "shell", "svc", "wifi", verb)
        try await adb(serial, "shell", "svc", "data", verb)
    }

    public func install(serial: String, apkPath: String) async throws {
        let output = try await invoker.runAllowingFailure(.adb, ["-s", serial, "install", "-r", apkPath])
        try AdbParser.checkInstall(output.text + output.errorText)
    }

    public func launch(serial: String, package: String) async throws {
        try await adb(serial, "shell", "monkey", "-p", package, "-c", Self.launcherCategory, "1")
    }

    @discardableResult
    private func adb(_ serial: String, _ arguments: String...) async throws -> CommandOutput {
        try await invoker.run(.adb, ["-s", serial] + arguments)
    }
}
