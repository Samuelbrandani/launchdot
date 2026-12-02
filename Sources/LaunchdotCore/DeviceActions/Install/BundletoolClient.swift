import Foundation

struct BundletoolClient: Sendable {
    let invoker: ToolInvoker

    func install(bundle: URL, serial: String, workDirectory: URL = FileManager.default.temporaryDirectory) async throws {
        let apkSet = workDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).apks")
        defer { try? FileManager.default.removeItem(at: apkSet) }
        let adbArguments = invoker.locator.locate(.adb).map { ["--adb=\($0.path)"] } ?? []
        try await invoker.run(
            .bundletool,
            ["build-apks", "--bundle=\(bundle.path)", "--output=\(apkSet.path)", "--connected-device", "--device-id=\(serial)", "--overwrite"] + adbArguments
        )
        try await invoker.run(
            .bundletool,
            ["install-apks", "--apks=\(apkSet.path)", "--device-id=\(serial)"] + adbArguments
        )
    }
}
