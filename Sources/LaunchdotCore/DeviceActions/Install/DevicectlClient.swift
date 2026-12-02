import Foundation

struct DevicectlClient: Sendable {
    let invoker: ToolInvoker

    func install(deviceID: String, path: String) async throws {
        try await invoker.run(.xcrun, ["devicectl", "device", "install", "app", "--device", deviceID, path])
    }

    func launch(deviceID: String, bundleIdentifier: String) async throws {
        try await invoker.run(.xcrun, ["devicectl", "device", "process", "launch", "--device", deviceID, bundleIdentifier])
    }
}
