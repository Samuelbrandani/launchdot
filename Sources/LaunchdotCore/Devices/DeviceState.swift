public enum DeviceState: String, Codable, Sendable {
    case booted
    case offline
    case available
}

extension Device {
    func settingState(_ state: DeviceState) -> Device {
        Device(id: id, name: name, platform: platform, kind: kind, state: state)
    }
}
