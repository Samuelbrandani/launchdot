import XCTest
@testable import LaunchdotCore

final class RCFileStampsTests: XCTestCase {
    func testStampsCoverEveryRcFileAndOnlyExistingOnesHaveADate() throws {
        let temp = try TempDirectory()
        try temp.makeDirectory("home")
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)

        let stamps = RCFileStamps.current(home: temp.path("home"))

        XCTAssertEqual(stamps.map(\.name), [".zshenv", ".zprofile", ".zshrc", ".bash_profile", ".profile"])
        XCTAssertEqual(stamps.first { $0.name == ".zshrc" }?.modifiedAt, 1_700_000_000)
        XCTAssertNil(stamps.first { $0.name == ".zprofile" }?.modifiedAt)
    }

    func testStampChangesWhenFileIsTouched() throws {
        let temp = try TempDirectory()
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)
        let before = RCFileStamps.current(home: temp.path("home"))
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_500)
        XCTAssertNotEqual(before, RCFileStamps.current(home: temp.path("home")))
    }

    func testStampFollowsSymlinkedRcFileToItsTarget() throws {
        let temp = try TempDirectory()
        try temp.makeDirectory("home")
        try temp.write("dotfiles/zshrc", "export A=1")
        try temp.setModificationDate("dotfiles/zshrc", secondsSince1970: 1_700_000_000)
        try FileManager.default.createSymbolicLink(
            at: temp.path("home/.zshrc"),
            withDestinationURL: temp.path("dotfiles/zshrc")
        )

        let before = RCFileStamps.current(home: temp.path("home"))
        XCTAssertEqual(before.first { $0.name == ".zshrc" }?.modifiedAt, 1_700_000_000)

        try temp.setModificationDate("dotfiles/zshrc", secondsSince1970: 1_700_000_500)
        let after = RCFileStamps.current(home: temp.path("home"))
        XCTAssertEqual(after.first { $0.name == ".zshrc" }?.modifiedAt, 1_700_000_500)
    }

    func testFallbackAppendsToolDirectoriesAfterExistingPath() {
        let home = URL(fileURLWithPath: "/Users/dev")
        let environment = EnvironmentFallback.environment(base: ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"], home: home)
        XCTAssertEqual(
            environment["PATH"],
            "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin:/Users/dev/.local/bin:/Users/dev/fvm/default/bin"
        )
        XCTAssertEqual(environment["LANG"], "en_US.UTF-8")
    }

    func testFallbackDoesNotDuplicateDirectories() {
        let home = URL(fileURLWithPath: "/Users/dev")
        let environment = EnvironmentFallback.environment(base: ["PATH": "/usr/local/bin:/usr/bin"], home: home)
        XCTAssertEqual(
            environment["PATH"],
            "/usr/local/bin:/usr/bin:/opt/homebrew/bin:/Users/dev/.local/bin:/Users/dev/fvm/default/bin"
        )
    }

    func testFallbackUsesSystemPathWhenBaseHasNone() {
        let environment = EnvironmentFallback.environment(base: [:], home: URL(fileURLWithPath: "/Users/dev"))
        XCTAssertTrue(environment["PATH"]?.hasPrefix("/usr/bin:/bin:/usr/sbin:/sbin:") == true)
    }
}
