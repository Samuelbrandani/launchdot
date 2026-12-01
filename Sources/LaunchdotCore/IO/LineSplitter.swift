import Foundation

public struct LineSplitter: Sendable {
    private static let newline: UInt8 = 0x0A
    private static let carriageReturn: UInt8 = 0x0D

    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        var lineStart = buffer.startIndex
        while let newlineIndex = buffer[lineStart...].firstIndex(of: Self.newline) {
            lines.append(Self.decode(buffer[lineStart..<newlineIndex]))
            lineStart = buffer.index(after: newlineIndex)
        }
        buffer.removeSubrange(buffer.startIndex..<lineStart)
        return lines
    }

    public mutating func flush() -> [String] {
        guard !buffer.isEmpty else { return [] }
        let remainder = Self.decode(buffer[...])
        buffer.removeAll()
        return [remainder]
    }

    private static func decode(_ bytes: Data.SubSequence) -> String {
        var line = bytes
        if line.last == carriageReturn {
            line = line.dropLast()
        }
        return String(decoding: line, as: UTF8.self)
    }
}
