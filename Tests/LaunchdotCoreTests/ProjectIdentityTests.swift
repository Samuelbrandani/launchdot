import XCTest
@testable import LaunchdotCore

final class ProjectIdentityTests: XCTestCase {
    func testProjectsSharingARootButNotAWorkingDirectoryHaveDistinctIds() {
        let root = URL(fileURLWithPath: "/tmp/mono")
        let app = Project(name: "app", root: root, workingDirectory: "packages/app")
        let admin = Project(name: "admin", root: root, workingDirectory: "packages/admin")
        XCTAssertNotEqual(app.id, admin.id)
        XCTAssertEqual(app.id, "/tmp/mono/packages/app")
    }

    func testProjectWithoutWorkingDirectoryKeepsRootPathAsId() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        XCTAssertEqual(project.id, "/tmp/demo")
    }
}
