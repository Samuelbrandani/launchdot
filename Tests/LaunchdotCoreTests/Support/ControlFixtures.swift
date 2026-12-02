import Foundation
@testable import LaunchdotCore

enum ControlFixtures {
    static func detected(
        _ name: String,
        root: String,
        workingDirectory: String? = nil,
        targets: [String] = ["default"]
    ) -> DetectedProject {
        DetectedProject(
            project: Project(name: name, root: URL(fileURLWithPath: root), workingDirectory: workingDirectory),
            targets: targets.map { Target(name: $0) },
            source: .detected
        )
    }

    static func device(
        _ id: String,
        name: String? = nil,
        platform: DevicePlatform = .ios,
        kind: DeviceKind = .simulator,
        state: DeviceState = .booted
    ) -> Device {
        Device(id: id, name: name ?? id, platform: platform, kind: kind, state: state)
    }
}
