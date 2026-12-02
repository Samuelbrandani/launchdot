import Foundation

public enum CLIInstallStatus: Equatable, Sendable {
    case notInstalled
    case installed
    case pointsElsewhere(URL)
    case blockedByFile
}

public enum CLIInstallError: Error, Equatable, Sendable {
    case helperMissing(URL)
    case blockedByExistingFile(URL)
}

extension CLIInstallError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .helperMissing(let url):
            return "The command line tool is not bundled with this build (\(url.path))."
        case .blockedByExistingFile(let url):
            return "\(url.path) already exists and is not a symlink. Remove it and try again."
        }
    }
}

public struct CLIInstaller: Sendable {
    public static let commandName = "launchdot"

    public let helperURL: URL
    public let installDirectory: URL

    public init(helperURL: URL, installDirectory: URL) {
        self.helperURL = helperURL
        self.installDirectory = installDirectory
    }

    public static func standard(
        bundle: Bundle = .main,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> CLIInstaller {
        CLIInstaller(
            helperURL: bundle.bundleURL.appendingPathComponent("Contents/Helpers/\(commandName)"),
            installDirectory: home.appendingPathComponent(".local/bin", isDirectory: true)
        )
    }

    public var linkURL: URL {
        installDirectory.appendingPathComponent(Self.commandName)
    }

    public var isHelperAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: helperURL.path)
    }

    public func isInstallDirectoryOnPath(_ searchPath: String) -> Bool {
        let target = installDirectory.standardizedFileURL.path
        return searchPath.split(separator: ":").contains {
            URL(fileURLWithPath: String($0)).standardizedFileURL.path == target
        }
    }

    public func status() -> CLIInstallStatus {
        switch Self.entry(at: linkURL) {
        case .missing:
            return .notInstalled
        case .symlink(let destination):
            return destination == helperURL.path ? .installed : .pointsElsewhere(URL(fileURLWithPath: destination))
        case .other:
            return .blockedByFile
        }
    }

    @discardableResult
    public func install() throws -> URL {
        guard isHelperAvailable else {
            throw CLIInstallError.helperMissing(helperURL)
        }
        try FileManager.default.createDirectory(at: installDirectory, withIntermediateDirectories: true)
        switch Self.entry(at: linkURL) {
        case .missing:
            break
        case .symlink:
            try FileManager.default.removeItem(at: linkURL)
        case .other:
            throw CLIInstallError.blockedByExistingFile(linkURL)
        }
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: helperURL)
        return linkURL
    }

    public func uninstall() throws {
        guard status() == .installed else { return }
        try FileManager.default.removeItem(at: linkURL)
    }

    private enum Entry {
        case missing
        case symlink(destination: String)
        case other
    }

    private static func entry(at url: URL) -> Entry {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return .missing
        }
        guard (attributes[.type] as? FileAttributeType) == .typeSymbolicLink else {
            return .other
        }
        let destination = (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) ?? ""
        return .symlink(destination: destination)
    }
}
