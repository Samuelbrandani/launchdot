import Foundation

struct SimctlDevicesResponse: Decodable {
    let devices: [String: [SimctlDeviceRecord]]
}

struct SimctlDeviceRecord: Decodable {
    let udid: String
    let name: String
    let state: String
    let isAvailable: Bool?
}

struct SimctlRuntimesResponse: Decodable {
    let runtimes: [SimctlRuntimeRecord]
}

struct SimctlRuntimeRecord: Decodable {
    let identifier: String
    let name: String
    let version: String
    let isAvailable: Bool?
    let supportedDeviceTypes: [SimctlDeviceTypeRecord]?
}

struct SimctlDeviceTypeRecord: Decodable {
    let identifier: String
    let name: String
}

public enum SimctlParser {
    private static let iosRuntimeMarker = ".iOS-"

    public static func simulators(from data: Data) throws -> [Simulator] {
        guard let response = try? JSONDecoder().decode(SimctlDevicesResponse.self, from: data) else {
            throw DeviceActionError.malformedOutput("simctl list devices")
        }
        var simulators: [Simulator] = []
        for (runtimeIdentifier, records) in response.devices where runtimeIdentifier.contains(iosRuntimeMarker) {
            let runtimeName = SimulatorRuntime.displayName(forIdentifier: runtimeIdentifier)
            for record in records where record.isAvailable != false {
                simulators.append(Simulator(
                    udid: record.udid,
                    name: record.name,
                    runtimeIdentifier: runtimeIdentifier,
                    runtimeName: runtimeName,
                    state: SimulatorState(simctlValue: record.state)
                ))
            }
        }
        return simulators.sorted(by: simulatorOrder)
    }

    public static func runtimes(from data: Data) throws -> [SimulatorRuntime] {
        guard let response = try? JSONDecoder().decode(SimctlRuntimesResponse.self, from: data) else {
            throw DeviceActionError.malformedOutput("simctl list runtimes")
        }
        return response.runtimes
            .filter { $0.identifier.contains(iosRuntimeMarker) && $0.isAvailable != false }
            .map { record in
                SimulatorRuntime(
                    identifier: record.identifier,
                    name: record.name,
                    version: record.version,
                    supportedDeviceTypes: (record.supportedDeviceTypes ?? []).map {
                        SimulatorDeviceType(identifier: $0.identifier, name: $0.name)
                    }
                )
            }
            .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    private static func simulatorOrder(_ lhs: Simulator, _ rhs: Simulator) -> Bool {
        if lhs.runtimeIdentifier != rhs.runtimeIdentifier {
            return lhs.runtimeIdentifier.compare(rhs.runtimeIdentifier, options: .numeric) == .orderedDescending
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
