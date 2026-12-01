import XCTest
@testable import LaunchdotCore

final class ModelTests: XCTestCase {
    func testRunDirectoryIsRootWhenNoWorkingDirectory() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        XCTAssertEqual(project.runDirectory.path, "/tmp/demo")
    }

    func testRunDirectoryAppendsWorkingDirectory() {
        let project = Project(name: "isa-atende", root: URL(fileURLWithPath: "/tmp/isa"), workingDirectory: "packages/app")
        XCTAssertEqual(project.runDirectory.path, "/tmp/isa/packages/app")
    }

    func testProjectIdentityIsRootPath() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        XCTAssertEqual(project.id, "/tmp/demo")
    }

    func testTargetDefaults() {
        let target = Target(name: "default")
        XCTAssertNil(target.flavor)
        XCTAssertNil(target.entry)
        XCTAssertTrue(target.defines.isEmpty)
        XCTAssertTrue(target.extraArguments.isEmpty)
        XCTAssertNil(target.webPort)
    }
}
