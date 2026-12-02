import Foundation

public struct AvdManagerClient: Sendable {
    private static let earlyExitWindow: Duration = .milliseconds(1500)
    private static let hardwareProfileAnswer = "no\n"
    private static let validNamePattern = "^[A-Za-z0-9._-]+$"

    let environment: [String: String]
    let invoker: ToolInvoker

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil, javaHome: JavaHomeResolver = JavaHomeResolver()) {
        let environment = javaHome.environment(for: environment)
        self.environment = environment
        invoker = ToolInvoker(
            runner: runner ?? ProcessCommandRunner(environment: environment),
            locator: locator ?? ToolLocator(environment: environment)
        )
    }

    public func avds() async throws -> [AvdInfo] {
        let emulatorNames = try? await invoker.run(.emulator, ["-list-avds"])
            .text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: Self.validNamePattern, options: .regularExpression) != nil }
        guard let emulatorNames else {
            let output = try await invoker.run(.avdmanager, ["list", "avd"])
            return AvdParser.avds(from: output.text)
        }
        let detailed = (try? await invoker.run(.avdmanager, ["list", "avd"])).map { AvdParser.avds(from: $0.text) } ?? []
        let detailsByName = Dictionary(detailed.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let listedByEmulator = emulatorNames.map { detailsByName[$0] ?? AvdInfo(name: $0) }
        let emulatorNameSet = Set(emulatorNames)
        return listedByEmulator + detailed.filter { !emulatorNameSet.contains($0.name) }
    }

    public func systemImages() async throws -> [SystemImage] {
        let output = try await invoker.run(.sdkmanager, ["--list_installed"])
        return AvdParser.systemImages(from: output.text)
    }

    public func deviceProfiles() async throws -> [String] {
        let output = try await invoker.run(.avdmanager, ["list", "device", "-c"])
        return AvdParser.deviceProfiles(from: output.text)
    }

    public func create(name: String, systemImagePackage: String, deviceProfile: String) async throws {
        guard name.range(of: Self.validNamePattern, options: .regularExpression) != nil else {
            throw DeviceActionError.invalidName(name)
        }
        try await invoker.run(
            .avdmanager,
            ["create", "avd", "-n", name, "-k", systemImagePackage, "-d", deviceProfile],
            input: Self.hardwareProfileAnswer
        )
    }

    public func delete(name: String) async throws {
        try await invoker.run(.avdmanager, ["delete", "avd", "-n", name])
    }

    public func launch(name: String, coldBoot: Bool, wipeData: Bool) async throws {
        var arguments = ["-avd", name]
        if coldBoot { arguments.append("-no-snapshot-load") }
        if wipeData { arguments.append("-wipe-data") }
        let running = try invoker.start(.emulator, arguments)
        if let code = await running.exitCode(within: Self.earlyExitWindow) {
            throw DeviceActionError.emulatorExited(code)
        }
    }
}
