import XCTest

final class IdentityLintTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Sources/LaunchdotUI")

    private static let forbidden = [
        ".system(size:",
        ".foregroundStyle(.secondary)",
        "SessionPalette",
        "Color(.sRGB",
        "NSColor(srgbRed",
        "NSColor(red:"
    ]

    static let identityScopes = ["Views", "Sessions", "Log", "Processes", "Moon", "Chrome", "PanelView.swift"]

    private func swiftFiles(in scopes: [String]) throws -> [URL] {
        try scopes.flatMap { scope -> [URL] in
            let url = Self.sources.appendingPathComponent(scope)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
            guard isDirectory.boolValue else { return [url] }
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "swift" }
        }
    }

    func violations(in scopes: [String]) throws -> [String] {
        try swiftFiles(in: scopes).flatMap { file -> [String] in
            let text = try String(contentsOf: file, encoding: .utf8)
            return Self.forbidden.filter { text.contains($0) }.map { "\(file.lastPathComponent): \($0)" }
        }
        .sorted()
    }

    func testDotAndPanelViewsUseIdentityTokens() throws {
        XCTAssertEqual(try violations(in: Self.identityScopes), [])
    }
}
