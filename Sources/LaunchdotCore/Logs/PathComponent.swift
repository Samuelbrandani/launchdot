import Foundation

public enum PathComponent {
    private static let forbidden: Set<Character> = ["/", ":", "\\", "\0"]
    private static let placeholder = "_"

    public static func sanitized(_ name: String) -> String {
        var result = String(name.map { forbidden.contains($0) ? Character(placeholder) : $0 })
        result = result.trimmingCharacters(in: .whitespaces)
        if result.hasPrefix(".") {
            result = placeholder + String(result.dropFirst())
        }
        return result.isEmpty ? placeholder : result
    }
}
