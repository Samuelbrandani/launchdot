import Foundation

public enum AvdParser {
    private static let unloadableSectionMarker = "could not be loaded"
    private static let systemImagePrefix = "system-images;"
    private static let tagABIMarker = "Tag/ABI:"

    private enum AvdField: String {
        case name = "Name:"
        case device = "Device:"
        case path = "Path:"
        case target = "Target:"
        case basedOn = "Based on:"
    }

    public static func avds(from text: String) -> [AvdInfo] {
        var avds: [AvdInfo] = []
        var current: AvdBuilder?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.contains(unloadableSectionMarker) { break }
            guard let (field, value) = matchField(in: line) else { continue }
            if field == .name {
                if let finished = current?.build() { avds.append(finished) }
                current = AvdBuilder(name: value)
            } else {
                current?.set(field, value)
            }
        }
        if let finished = current?.build() { avds.append(finished) }
        return avds
    }

    public static func systemImages(from text: String) -> [SystemImage] {
        text.split(whereSeparator: \.isNewline)
            .compactMap { systemImage(from: $0.trimmingCharacters(in: .whitespaces)) }
            .sorted { lhs, rhs in
                if lhs.apiLevel != rhs.apiLevel {
                    return lhs.apiLevel.compare(rhs.apiLevel, options: .numeric) == .orderedDescending
                }
                if lhs.tag != rhs.tag { return lhs.tag < rhs.tag }
                if lhs.abi != rhs.abi { return lhs.abi < rhs.abi }
                return lhs.packageID < rhs.packageID
            }
    }

    public static func deviceProfiles(from text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func matchField(in line: String) -> (AvdField, String)? {
        for candidate in [AvdField.name, .device, .path, .target, .basedOn] where line.hasPrefix(candidate.rawValue) {
            return (candidate, line.dropFirst(candidate.rawValue.count).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func profileID(fromDeviceValue value: String) -> String {
        guard value.hasSuffix(")"), let range = value.range(of: " (", options: .backwards) else { return value }
        return String(value[..<range.lowerBound])
    }

    private static func systemImage(from line: String) -> SystemImage? {
        guard line.hasPrefix(systemImagePrefix) else { return nil }
        let columns = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard columns.count >= 3 else { return nil }
        let parts = columns[0].split(separator: ";").map(String.init)
        guard parts.count == 4 else { return nil }
        return SystemImage(packageID: columns[0], apiLevel: parts[1], tag: parts[2], abi: parts[3], description: columns[2])
    }

    private struct AvdBuilder {
        let name: String
        var deviceProfile: String?
        var path: String?
        var target: String?
        var tagABI: String?

        init(name: String) {
            self.name = name
        }

        mutating func set(_ field: AvdField, _ value: String) {
            switch field {
            case .name:
                break
            case .device:
                deviceProfile = AvdParser.profileID(fromDeviceValue: value)
            case .path:
                path = value
            case .target:
                target = value
            case .basedOn:
                if let range = value.range(of: AvdParser.tagABIMarker) {
                    tagABI = value[range.upperBound...].trimmingCharacters(in: .whitespaces)
                }
            }
        }

        func build() -> AvdInfo {
            AvdInfo(name: name, deviceProfile: deviceProfile, path: path, target: target, tagABI: tagABI)
        }
    }
}
