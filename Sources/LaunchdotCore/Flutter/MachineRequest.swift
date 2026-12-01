import Foundation

enum MachineMethod: String, Encodable {
    case appRestart = "app.restart"
    case appStop = "app.stop"
}

struct MachineRequest: Encodable {
    let method: MachineMethod
    let params: MachineRequestParams
    let id: Int

    static func restart(appId: String, fullRestart: Bool, id: Int) -> MachineRequest {
        MachineRequest(
            method: .appRestart,
            params: MachineRequestParams(appId: appId, fullRestart: fullRestart, pause: false),
            id: id
        )
    }

    static func stop(appId: String, id: Int) -> MachineRequest {
        MachineRequest(
            method: .appStop,
            params: MachineRequestParams(appId: appId, fullRestart: nil, pause: nil),
            id: id
        )
    }

    func encodedLine() throws -> String {
        let data = try JSONEncoder().encode([self])
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

struct MachineRequestParams: Encodable {
    let appId: String
    let fullRestart: Bool?
    let pause: Bool?
}
