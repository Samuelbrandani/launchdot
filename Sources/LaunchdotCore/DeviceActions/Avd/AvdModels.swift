import Foundation

public struct AvdInfo: Identifiable, Hashable, Sendable {
    public let name: String
    public let deviceProfile: String?
    public let path: String?
    public let target: String?
    public let tagABI: String?

    public init(name: String, deviceProfile: String? = nil, path: String? = nil, target: String? = nil, tagABI: String? = nil) {
        self.name = name
        self.deviceProfile = deviceProfile
        self.path = path
        self.target = target
        self.tagABI = tagABI
    }

    public var id: String { name }

    public var displayName: String { name.replacingOccurrences(of: "_", with: " ") }

    public var device: Device {
        Device(id: name, name: displayName, platform: .android, kind: .emulator, state: .available)
    }
}

public struct SystemImage: Identifiable, Hashable, Sendable {
    public let packageID: String
    public let apiLevel: String
    public let tag: String
    public let abi: String
    public let description: String

    public init(packageID: String, apiLevel: String, tag: String, abi: String, description: String) {
        self.packageID = packageID
        self.apiLevel = apiLevel
        self.tag = tag
        self.abi = abi
        self.description = description
    }

    public var id: String { packageID }
}
