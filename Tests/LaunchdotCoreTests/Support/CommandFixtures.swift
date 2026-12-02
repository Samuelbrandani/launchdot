import Foundation
import XCTest

enum CommandFixtures {
    static func url(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> URL {
        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        return try XCTUnwrap(
            Bundle.module.url(forResource: base, withExtension: pathExtension, subdirectory: "Fixtures"),
            "Missing fixture \(name)",
            file: file,
            line: line
        )
    }

    static func text(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        try String(contentsOf: url(name, file: file, line: line), encoding: .utf8)
    }
}
