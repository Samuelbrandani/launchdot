import Foundation

public enum ShellRCFile: String, CaseIterable, Codable, Sendable {
    case zshenv = ".zshenv"
    case zprofile = ".zprofile"
    case zshrc = ".zshrc"
    case bashProfile = ".bash_profile"
    case profile = ".profile"
}

public struct RCFileStamp: Codable, Hashable, Sendable {
    public let file: ShellRCFile
    public let modifiedAt: TimeInterval?

    public init(file: ShellRCFile, modifiedAt: TimeInterval?) {
        self.file = file
        self.modifiedAt = modifiedAt
    }
}

public enum RCFileStamps {
    public static func current(home: URL) -> [RCFileStamp] {
        ShellRCFile.allCases.map { file in
            let path = home.appendingPathComponent(file.rawValue).resolvingSymlinksInPath().path
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            let date = attributes?[.modificationDate] as? Date
            return RCFileStamp(file: file, modifiedAt: date?.timeIntervalSince1970)
        }
    }
}
