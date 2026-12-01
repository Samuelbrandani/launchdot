import Foundation
@testable import LaunchdotCore

final class TempDirectory {
    let url: URL

    init() throws {
        let unique = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchdot-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: unique, withIntermediateDirectories: true)
        url = unique.canonicalFolder
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func path(_ relative: String) -> URL {
        url.appendingPathComponent(relative)
    }

    @discardableResult
    func makeDirectory(_ relative: String) throws -> URL {
        let directory = path(relative)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @discardableResult
    func write(_ relative: String, _ contents: String = "") throws -> URL {
        let file = path(relative)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    func remove(_ relative: String) throws {
        try FileManager.default.removeItem(at: path(relative))
    }

    func setModificationDate(_ relative: String, secondsSince1970: TimeInterval) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: secondsSince1970)],
            ofItemAtPath: path(relative).path
        )
    }

    func makeSymbolicLink(_ relative: String, to destination: URL) throws {
        try FileManager.default.createDirectory(at: path(relative).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: path(relative), withDestinationURL: destination)
    }
}
