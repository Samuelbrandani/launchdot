import Foundation

public struct ProcessRecord: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let userID: UInt32
    public let name: String
    public let startedAt: Date
    public let residentBytes: UInt64

    public init(pid: Int32, parentPID: Int32, userID: UInt32, name: String, startedAt: Date, residentBytes: UInt64) {
        self.pid = pid
        self.parentPID = parentPID
        self.userID = userID
        self.name = name
        self.startedAt = startedAt
        self.residentBytes = residentBytes
    }
}

public struct ProcessCommandLine: Equatable, Sendable {
    public let executablePath: String
    public let arguments: [String]

    public init(executablePath: String, arguments: [String]) {
        self.executablePath = executablePath
        self.arguments = arguments
    }

    public var executableName: String {
        let source = executablePath.isEmpty ? (arguments.first ?? "") : executablePath
        return (source as NSString).lastPathComponent
    }

    public var text: String {
        arguments.isEmpty ? executablePath : arguments.joined(separator: " ")
    }
}

public protocol ProcessTable: Sendable {
    func allPIDs() -> [Int32]
    func record(for pid: Int32) -> ProcessRecord?
    func commandLine(for pid: Int32) -> ProcessCommandLine?
    func listeningPorts(for pid: Int32) -> [UInt16]
}
