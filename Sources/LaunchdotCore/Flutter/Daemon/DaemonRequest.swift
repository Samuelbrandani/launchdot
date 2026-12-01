import Foundation

enum DaemonMethod: String, Encodable {
    case deviceEnable = "device.enable"
    case deviceDisable = "device.disable"
    case deviceGetDevices = "device.getDevices"
    case emulatorGetEmulators = "emulator.getEmulators"
    case emulatorLaunch = "emulator.launch"
    case daemonShutdown = "daemon.shutdown"
}

struct DaemonRequestParams: Encodable {
    let emulatorId: String?
    let coldBoot: Bool?
}

struct DaemonRequest: Encodable {
    let method: DaemonMethod
    let params: DaemonRequestParams?
    let id: Int

    func encodedLine() throws -> String {
        let data = try JSONEncoder().encode([self])
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}
