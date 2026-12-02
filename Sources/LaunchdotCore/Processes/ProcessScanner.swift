import Foundation

public struct ProcessScanner: Sendable {
    private static let maximumAncestorDepth = 64

    private struct Candidate {
        let record: ProcessRecord
        let commandLine: ProcessCommandLine
        let kind: ManagedProcessKind
    }

    private let table: any ProcessTable
    private let userID: UInt32
    private let launchdotPID: Int32

    public init(table: any ProcessTable, userID: UInt32 = getuid(), launchdotPID: Int32 = getpid()) {
        self.table = table
        self.userID = userID
        self.launchdotPID = launchdotPID
    }

    public func scan(includePorts: Bool) -> [ManagedProcess] {
        scan(includePorts: includePorts, sessionRoots: [:])
    }

    public func scan(includePorts: Bool, sessionRoots: [UUID: Int32]) -> [ManagedProcess] {
        let signpost = Signposts.begin(.processScan)
        defer { Signposts.end(signpost) }
        let records = ownRecords()
        let sessionByRoot = Dictionary(sessionRoots.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        let candidates = records.values
            .compactMap { candidate(for: $0, isSessionRoot: sessionByRoot[$0.pid] != nil) }
            .filter { isListed($0.record.pid, records: records, sessionByRoot: sessionByRoot) }
        let childrenByParent = candidates.contains { ProcessClassifier.aggregatesDescendantMemory(name: $0.record.name) }
            ? Dictionary(grouping: records.values, by: \.parentPID)
            : [:]
        return candidates
            .map { candidate in
                ManagedProcess(
                    id: candidate.record.pid,
                    command: candidate.commandLine.text,
                    kind: candidate.kind,
                    ownerSessionID: owner(of: candidate.record.pid, records: records, sessionByRoot: sessionByRoot),
                    residentBytes: residentBytes(of: candidate.record, childrenByParent: childrenByParent),
                    startedAt: candidate.record.startedAt,
                    listeningPorts: includePorts ? Set(table.listeningPorts(for: candidate.record.pid)).sorted() : []
                )
            }
            .sorted { lhs, rhs in
                lhs.residentBytes != rhs.residentBytes ? lhs.residentBytes > rhs.residentBytes : lhs.id < rhs.id
            }
    }

    public func processListening(on port: UInt16) -> Int32? {
        table.allPIDs().first { pid in
            guard let record = table.record(for: pid), record.userID == userID else { return false }
            return table.listeningPorts(for: pid).contains(port)
        }
    }

    private func ownRecords() -> [Int32: ProcessRecord] {
        var records: [Int32: ProcessRecord] = [:]
        for pid in table.allPIDs() {
            if let record = table.record(for: pid), record.userID == userID {
                records[pid] = record
            }
        }
        return records
    }

    private func candidate(for record: ProcessRecord, isSessionRoot: Bool) -> Candidate? {
        guard isSessionRoot || ProcessClassifier.isCandidate(name: record.name) else { return nil }
        let commandLine = table.commandLine(for: record.pid)
            ?? ProcessCommandLine(executablePath: record.name, arguments: [])
        let kind = ProcessClassifier.kind(for: commandLine)
        guard isSessionRoot || kind != .other else { return nil }
        return Candidate(record: record, commandLine: commandLine, kind: kind)
    }

    private func isListed(_ pid: Int32, records: [Int32: ProcessRecord], sessionByRoot: [Int32: UUID]) -> Bool {
        if owner(of: pid, records: records, sessionByRoot: sessionByRoot) != nil {
            return true
        }
        return firstAncestor(of: pid, records: records) { $0 == launchdotPID } == nil
    }

    private func owner(of pid: Int32, records: [Int32: ProcessRecord], sessionByRoot: [Int32: UUID]) -> UUID? {
        firstAncestor(of: pid, records: records) { sessionByRoot[$0] != nil }.flatMap { sessionByRoot[$0] }
    }

    private func firstAncestor(of pid: Int32, records: [Int32: ProcessRecord], where matches: (Int32) -> Bool) -> Int32? {
        var current = pid
        for _ in 0..<Self.maximumAncestorDepth {
            if matches(current) {
                return current
            }
            guard let parent = records[current]?.parentPID, parent > 1 else { return nil }
            current = parent
        }
        return nil
    }

    private func residentBytes(of record: ProcessRecord, childrenByParent: [Int32: [ProcessRecord]]) -> UInt64 {
        guard ProcessClassifier.aggregatesDescendantMemory(name: record.name) else { return record.residentBytes }
        var total: UInt64 = 0
        var pending = [record]
        var visited: Set<Int32> = []
        while let next = pending.popLast() {
            guard visited.insert(next.pid).inserted else { continue }
            total += next.residentBytes
            pending.append(contentsOf: childrenByParent[next.pid] ?? [])
        }
        return total
    }
}
