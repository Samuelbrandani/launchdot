import Foundation
@testable import LaunchdotCore

final class FakeProcessTable: ProcessTable, @unchecked Sendable {
    struct Entry {
        let record: ProcessRecord
        let commandLine: ProcessCommandLine?
        let ports: [UInt16]
    }

    static let currentUser: UInt32 = 501
    static let otherUser: UInt32 = 0
    static let epoch = Date(timeIntervalSince1970: 1_000)

    private let entries: LockedValue<[Int32: Entry]>
    let listCalls = LockedValue(0)
    let commandLineCalls = LockedValue<[Int32]>([])
    let portCalls = LockedValue<[Int32]>([])

    init(_ entries: [Entry] = []) {
        self.entries = LockedValue(Dictionary(uniqueKeysWithValues: entries.map { ($0.record.pid, $0) }))
    }

    func replace(with entries: [Entry]) {
        self.entries.mutate { $0 = Dictionary(uniqueKeysWithValues: entries.map { ($0.record.pid, $0) }) }
    }

    func allPIDs() -> [Int32] {
        listCalls.mutate { $0 += 1 }
        return entries.value.keys.sorted()
    }

    func record(for pid: Int32) -> ProcessRecord? {
        entries.value[pid]?.record
    }

    func commandLine(for pid: Int32) -> ProcessCommandLine? {
        commandLineCalls.mutate { $0.append(pid) }
        return entries.value[pid]?.commandLine
    }

    func listeningPorts(for pid: Int32) -> [UInt16] {
        portCalls.mutate { $0.append(pid) }
        return entries.value[pid]?.ports ?? []
    }

    static func entry(
        _ pid: Int32,
        parent: Int32 = 1,
        name: String,
        path: String? = nil,
        arguments: [String]? = nil,
        resident: UInt64 = 1_048_576,
        user: UInt32 = currentUser,
        ports: [UInt16] = []
    ) -> Entry {
        Entry(
            record: ProcessRecord(pid: pid, parentPID: parent, userID: user, name: name, startedAt: epoch, residentBytes: resident),
            commandLine: ProcessCommandLine(executablePath: path ?? "/usr/bin/\(name)", arguments: arguments ?? [name]),
            ports: ports
        )
    }
}
