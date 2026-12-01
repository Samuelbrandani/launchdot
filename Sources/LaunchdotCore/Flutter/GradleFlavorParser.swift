import Foundation

enum GradleFlavorParser {
    private static let blockName = "productFlavors"

    private enum CreatorFunction: String, CaseIterable {
        case create
        case register
        case maybeCreate
    }

    static func flavorNames(in source: String) -> [String] {
        let text = strippingComments(from: source)
        guard let body = productFlavorsBody(in: text) else { return [] }
        var seen = Set<String>()
        return topLevelHeaders(in: body)
            .compactMap(flavorName(fromHeader:))
            .filter { seen.insert($0).inserted }
    }

    private static func strippingComments(from source: String) -> [Character] {
        let characters = Array(source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        var result: [Character] = []
        var index = 0
        while index < characters.count {
            let current = characters[index]
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            if current == "/", next == "/", result.last != ":" {
                while index < characters.count, characters[index] != "\n" {
                    index += 1
                }
            } else if current == "/", next == "*" {
                index += 2
                while index + 1 < characters.count, !(characters[index] == "*" && characters[index + 1] == "/") {
                    index += 1
                }
                index += 2
            } else {
                result.append(current)
                index += 1
            }
        }
        return result
    }

    private static func productFlavorsBody(in text: [Character]) -> [Character]? {
        let needle = Array(blockName)
        var searchStart = 0
        while let start = firstIndex(of: needle, in: text, from: searchStart) {
            var cursor = start + needle.count
            while cursor < text.count, text[cursor].isWhitespace {
                cursor += 1
            }
            if cursor < text.count, text[cursor] == "{" {
                return matchedBody(in: text, openingBraceAt: cursor)
            }
            searchStart = start + needle.count
        }
        return nil
    }

    private static func firstIndex(of needle: [Character], in text: [Character], from start: Int) -> Int? {
        var index = start
        while index + needle.count <= text.count {
            if Array(text[index..<index + needle.count]) == needle {
                return index
            }
            index += 1
        }
        return nil
    }

    private static func matchedBody(in text: [Character], openingBraceAt opening: Int) -> [Character]? {
        var depth = 0
        for index in opening..<text.count {
            if text[index] == "{" {
                depth += 1
            } else if text[index] == "}" {
                depth -= 1
                if depth == 0 {
                    return Array(text[(opening + 1)..<index])
                }
            }
        }
        return nil
    }

    private static func topLevelHeaders(in body: [Character]) -> [String] {
        var headers: [String] = []
        var depth = 0
        var line = ""
        var previousLine = ""
        for character in body {
            switch character {
            case "{":
                if depth == 0 {
                    let current = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    headers.append(current.isEmpty ? previousLine : current)
                    line = ""
                    previousLine = ""
                }
                depth += 1
            case "}":
                depth -= 1
                if depth == 0 {
                    line = ""
                    previousLine = ""
                }
            case "\n":
                if depth == 0 {
                    let current = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !current.isEmpty {
                        previousLine = current
                    }
                    line = ""
                }
            default:
                if depth == 0 {
                    line.append(character)
                }
            }
        }
        return headers
    }

    private static func flavorName(fromHeader header: String) -> String? {
        if isIdentifier(header) {
            return header
        }
        for creator in CreatorFunction.allCases.map(\.rawValue) {
            guard header.hasPrefix(creator + "("), header.hasSuffix(")") else { continue }
            let argument = header.dropFirst(creator.count + 1).dropLast().trimmingCharacters(in: .whitespaces)
            if argument.count >= 3,
               let quote = argument.first,
               quote == "\"" || quote == "'",
               argument.last == quote {
                return String(argument.dropFirst().dropLast())
            }
        }
        return nil
    }

    private static func isIdentifier(_ text: String) -> Bool {
        guard let first = text.first, first.isLetter || first == "_" else { return false }
        return text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}
