import Foundation

public enum ManagedProcessKind: String, Sendable {
    case flutterRun
    case flutterTools
    case dart
    case androidEmulator
    case iosSimulator
    case other

    public var isFlutterRelated: Bool { self != .other }
}

public struct ManagedProcess: Identifiable, Hashable, Sendable {
    public let id: Int32
    public let command: String
    public let kind: ManagedProcessKind
    public let ownerSessionID: UUID?
    public let residentBytes: UInt64
    public let startedAt: Date
    public let listeningPorts: [UInt16]

    public init(
        id: Int32,
        command: String,
        kind: ManagedProcessKind,
        ownerSessionID: UUID? = nil,
        residentBytes: UInt64 = 0,
        startedAt: Date = Date(timeIntervalSince1970: 0),
        listeningPorts: [UInt16] = []
    ) {
        self.id = id
        self.command = command
        self.kind = kind
        self.ownerSessionID = ownerSessionID
        self.residentBytes = residentBytes
        self.startedAt = startedAt
        self.listeningPorts = listeningPorts
    }
}
