import Foundation

public enum ProcArgumentsParser {
    private static let argumentCountSize = MemoryLayout<Int32>.size
    private static let maximumArgumentCount = 4_096

    public static func parse(_ bytes: UnsafeRawBufferPointer) -> ProcessCommandLine? {
        guard bytes.count > argumentCountSize else { return nil }
        let declaredCount = Int(bytes.loadUnaligned(fromByteOffset: 0, as: Int32.self))
        guard declaredCount >= 0 else { return nil }
        var cursor = argumentCountSize
        let executablePath = readString(from: bytes, cursor: &cursor)
        while cursor < bytes.count, bytes[cursor] == 0 {
            cursor += 1
        }
        var arguments: [String] = []
        while arguments.count < min(declaredCount, maximumArgumentCount), cursor < bytes.count {
            arguments.append(readString(from: bytes, cursor: &cursor))
        }
        return ProcessCommandLine(executablePath: executablePath, arguments: arguments)
    }

    private static func readString(from bytes: UnsafeRawBufferPointer, cursor: inout Int) -> String {
        let start = cursor
        while cursor < bytes.count, bytes[cursor] != 0 {
            cursor += 1
        }
        let text = String(decoding: UnsafeRawBufferPointer(rebasing: bytes[start..<cursor]), as: UTF8.self)
        if cursor < bytes.count {
            cursor += 1
        }
        return text
    }
}
