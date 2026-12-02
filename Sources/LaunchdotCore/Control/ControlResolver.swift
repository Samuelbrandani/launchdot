import Foundation

public enum PathMatching {
    public static func absolutePathIfPathLike(_ value: String, relativeTo directory: String) -> String? {
        guard value.hasPrefix(".") || value.hasPrefix("/") || value.hasPrefix("~") else { return nil }
        let expanded = (value as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: directory, isDirectory: true)).standardizedFileURL.path
    }

    static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func same(_ lhs: String, _ rhs: String) -> Bool {
        normalized(lhs) == normalized(rhs)
    }

    static func isInside(_ path: String, directory: String) -> Bool {
        let target = normalized(path)
        let base = normalized(directory)
        return target == base || target.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }
}

enum ControlResolver {
    static let defaultTargetName = "default"

    static func cleaned(_ reference: String?) -> String? {
        guard let trimmed = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func project(
        reference: String?,
        workingDirectory: String?,
        entries: [DetectedProject],
        recent: [Project]
    ) throws -> DetectedProject {
        guard !entries.isEmpty else {
            throw ControlError(.projectNotFound, "No projects are known to Launchdot. Add a scan root in Settings.")
        }
        let directory = cleaned(workingDirectory)
        if let reference = cleaned(reference) {
            return try named(reference, workingDirectory: directory, entries: entries)
        }
        if let directory, let found = try containing(directory, entries: entries) {
            return found
        }
        for candidate in recent {
            if let match = entries.first(where: { $0.project == candidate }) {
                return match
            }
        }
        if entries.count == 1 {
            return entries[0]
        }
        throw ControlError(
            .ambiguousProject,
            "Several projects are known. Pass a project name or run inside a project folder. Known projects:",
            details: entries.map(\.project.name)
        )
    }

    private static func named(_ reference: String, workingDirectory: String?, entries: [DetectedProject]) throws -> DetectedProject {
        let needle = reference.lowercased()
        var matches = entries.filter { $0.project.name.lowercased() == needle }
        if matches.isEmpty {
            matches = entries.filter {
                PathMatching.same($0.project.root.path, reference) || PathMatching.same($0.project.runDirectory.path, reference)
            }
        }
        guard !matches.isEmpty else {
            throw ControlError(.projectNotFound, "No project matches \"\(reference)\". Known projects:", details: entries.map(\.project.name))
        }
        if matches.count == 1 {
            return matches[0]
        }
        if let workingDirectory, let narrowed = try containing(workingDirectory, entries: matches) {
            return narrowed
        }
        throw ControlError(
            .ambiguousProject,
            "\"\(reference)\" matches several projects. Run inside the project folder or pass its path. Matches:",
            details: matches.map { $0.project.root.path }
        )
    }

    private static func containing(_ workingDirectory: String, entries: [DetectedProject]) throws -> DetectedProject? {
        let inside = entries.filter { PathMatching.isInside(workingDirectory, directory: $0.project.root.path) }
        guard !inside.isEmpty else { return nil }
        let insideRunDirectory = inside.filter { PathMatching.isInside(workingDirectory, directory: $0.project.runDirectory.path) }
        let usesRunDirectory = !insideRunDirectory.isEmpty
        let pool = usesRunDirectory ? insideRunDirectory : inside
        let anchor: (DetectedProject) -> Int = {
            PathMatching.normalized(usesRunDirectory ? $0.project.runDirectory.path : $0.project.root.path).count
        }
        let deepest = pool.map(anchor).max() ?? 0
        let best = pool.filter { anchor($0) == deepest }
        guard best.count == 1 else {
            throw ControlError(
                .ambiguousProject,
                "The current directory belongs to several projects. Pass a project name. Matches:",
                details: best.map(\.project.name)
            )
        }
        return best[0]
    }

    static func target(reference: String?, in detected: DetectedProject, last: LastSelection?) throws -> Target {
        let names = detected.targets.map(\.name)
        if let reference = cleaned(reference) {
            guard let found = detected.targets.first(where: { $0.name.caseInsensitiveCompare(reference) == .orderedSame }) else {
                throw ControlError(.targetNotFound, "\(detected.project.name) has no target \"\(reference)\". Targets:", details: names)
            }
            return found
        }
        if let last, let found = detected.targets.first(where: { $0.name == last.targetName }) {
            return found
        }
        if detected.targets.count == 1 {
            return detected.targets[0]
        }
        if let found = detected.targets.first(where: { $0.name == defaultTargetName }) {
            return found
        }
        guard let first = detected.targets.first else {
            throw ControlError(.targetNotFound, "\(detected.project.name) has no targets.")
        }
        return first
    }

    static func device(reference: String?, among devices: [Device], preferredID: String? = nil) throws -> Device {
        if let reference = cleaned(reference) {
            return try matching(reference, in: devices)
        }
        if let preferredID, let preferred = devices.first(where: { $0.id == preferredID }) {
            return preferred
        }
        switch devices.count {
        case 1:
            return devices[0]
        case 0:
            throw ControlError(.deviceNotFound, "No device is available.")
        default:
            throw ControlError(.noDeviceSelected, "Several devices are available. Pass a device. Devices:", details: devices.map(\.name))
        }
    }

    private static func matching(_ reference: String, in devices: [Device]) throws -> Device {
        if let byID = devices.first(where: { $0.id == reference }) {
            return byID
        }
        let needle = reference.lowercased()
        let exact = devices.filter { $0.name.lowercased() == needle }
        if exact.count == 1 {
            return exact[0]
        }
        let candidates = exact.isEmpty ? devices.filter { $0.name.lowercased().contains(needle) } : exact
        switch candidates.count {
        case 0:
            throw ControlError(.deviceNotFound, "No device matches \"\(reference)\". Devices:", details: devices.map(\.name))
        case 1:
            return candidates[0]
        default:
            throw ControlError(
                .ambiguousDevice,
                "\"\(reference)\" matches several devices. Use the device id. Matches:",
                details: candidates.map { "\($0.name) (\($0.id))" }
            )
        }
    }

    static func session(reference: String?, ids: [UUID], activeID: UUID?) throws -> UUID {
        if let reference = cleaned(reference) {
            let needle = reference.lowercased()
            let matches = ids.filter { $0.uuidString.lowercased().hasPrefix(needle) }
            switch matches.count {
            case 1:
                return matches[0]
            case 0:
                throw ControlError(.sessionNotFound, "No session matches \"\(reference)\". Sessions:", details: ids.map(shortID))
            default:
                throw ControlError(
                    .ambiguousSession,
                    "\"\(reference)\" matches several sessions. Use a longer prefix. Matches:",
                    details: matches.map { $0.uuidString.lowercased() }
                )
            }
        }
        if let activeID, ids.contains(activeID) {
            return activeID
        }
        if ids.count == 1 {
            return ids[0]
        }
        throw ControlError(
            .noActiveSession,
            ids.isEmpty ? "No session is running." : "No active session. Pass a session id. Sessions:",
            details: ids.map(shortID)
        )
    }

    private static func shortID(_ id: UUID) -> String {
        String(id.uuidString.lowercased().prefix(8))
    }
}
