import Foundation

struct DeviceCacheSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let devices: [Device]
    let emulators: [Emulator]

    init(devices: [Device], emulators: [Emulator]) {
        version = Self.currentVersion
        self.devices = devices
        self.emulators = emulators
    }
}

struct DeviceCacheStore: Sendable {
    let url: URL

    func load() -> DeviceCacheSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(DeviceCacheSnapshot.self, from: data),
              snapshot.version == DeviceCacheSnapshot.currentVersion else {
            return nil
        }
        return snapshot
    }

    func save(_ snapshot: DeviceCacheSnapshot) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }
}
