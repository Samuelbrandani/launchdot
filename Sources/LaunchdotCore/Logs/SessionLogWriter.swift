import Foundation

public enum SessionLogWriterError: Error, Equatable, Sendable {
    case cannotCreateFile
    case writeFailed(String)
}

public actor SessionLogWriter {
    public static let bufferLimit = 64 * 1024
    public static let defaultRotationBytes = 50 * 1024 * 1024

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Launchdot", isDirectory: true)
    }

    public nonisolated let fileURL: URL
    private let rotatedURL: URL
    private let rotateAtBytes: Int
    private var handle: FileHandle?
    private var currentSize = 0
    private var buffer = Data()
    private var isClosed = false
    public private(set) var failure: SessionLogWriterError?

    public init(directory: URL, projectName: String, sessionID: UUID, rotateAtBytes: Int) {
        let folder = directory.appendingPathComponent(PathComponent.sanitized(projectName), isDirectory: true)
        fileURL = folder.appendingPathComponent("\(sessionID.uuidString).log")
        rotatedURL = folder.appendingPathComponent("\(sessionID.uuidString).1.log")
        self.rotateAtBytes = rotateAtBytes
        buffer.reserveCapacity(Self.bufferLimit)
    }

    public func append(_ lines: [String]) async {
        guard !isClosed, failure == nil else { return }
        for line in lines {
            let encoded = Data((line + "\n").utf8)
            if !buffer.isEmpty, buffer.count + encoded.count > Self.bufferLimit {
                writeBuffer()
            }
            buffer.append(encoded)
        }
        writeBuffer()
    }

    public func close() async {
        guard !isClosed else { return }
        writeBuffer()
        isClosed = true
        try? handle?.close()
        handle = nil
    }

    private func writeBuffer() {
        guard !buffer.isEmpty else { return }
        defer { buffer.removeAll(keepingCapacity: true) }
        do {
            if currentSize > 0, currentSize + buffer.count > rotateAtBytes {
                try rotate()
            }
            let destination = try openHandle()
            try destination.write(contentsOf: buffer)
            currentSize += buffer.count
        } catch {
            failure = (error as? SessionLogWriterError) ?? .writeFailed(String(describing: error))
        }
    }

    private func openHandle() throws -> FileHandle {
        if let handle { return handle }
        let manager = FileManager.default
        try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: fileURL.path) {
            guard manager.createFile(atPath: fileURL.path, contents: nil) else {
                throw SessionLogWriterError.cannotCreateFile
            }
        }
        let opened = try FileHandle(forWritingTo: fileURL)
        currentSize = Int(try opened.seekToEnd())
        handle = opened
        return opened
    }

    private func rotate() throws {
        try handle?.close()
        handle = nil
        let manager = FileManager.default
        if manager.fileExists(atPath: rotatedURL.path) {
            try manager.removeItem(at: rotatedURL)
        }
        try manager.moveItem(at: fileURL, to: rotatedURL)
        currentSize = 0
    }
}
