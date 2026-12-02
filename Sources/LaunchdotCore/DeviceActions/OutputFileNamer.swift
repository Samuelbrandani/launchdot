import Foundation

enum OutputKind {
    case screenshot
    case recording

    var label: String {
        switch self {
        case .screenshot: "Screenshot"
        case .recording: "Recording"
        }
    }

    var fileExtension: String {
        switch self {
        case .screenshot: "png"
        case .recording: "mp4"
        }
    }
}

struct OutputFileNamer: Sendable {
    private static let timestampFormat = "yyyyMMdd-HHmmss"
    private static let firstCollisionSuffix = 2

    private let timeZone: TimeZone
    private let fileExists: @Sendable (String) -> Bool

    init(
        timeZone: TimeZone = .current,
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.timeZone = timeZone
        self.fileExists = fileExists
    }

    func fileURL(in directory: URL, kind: OutputKind, deviceName: String, date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = Self.timestampFormat
        let base = "Launchdot-\(kind.label)-\(Self.sanitized(deviceName))-\(formatter.string(from: date))"
        var candidate = directory.appendingPathComponent("\(base).\(kind.fileExtension)")
        var suffix = Self.firstCollisionSuffix
        while fileExists(candidate.path) {
            candidate = directory.appendingPathComponent("\(base)-\(suffix).\(kind.fileExtension)")
            suffix += 1
        }
        return candidate
    }

    static func sanitized(_ name: String) -> String {
        let mapped = name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        return String(mapped).split(separator: "-").joined(separator: "-")
    }
}
