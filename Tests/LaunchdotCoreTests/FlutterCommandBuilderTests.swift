import XCTest
@testable import LaunchdotCore

final class FlutterCommandBuilderTests: XCTestCase {
    private let iPhone = Device(id: "ABC-123", name: "iPhone 17", platform: .ios, kind: .simulator)

    func testMinimalCommand() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        let command = FlutterCommandBuilder.run(project: project, target: Target(name: "default"), device: iPhone)
        XCTAssertEqual(command.arguments, ["flutter", "run", "--machine", "-d", "ABC-123"])
        XCTAssertEqual(command.workingDirectory.path, "/tmp/demo")
    }

    func testFullTargetWithFVMAndWorkingDirectory() {
        let project = Project(name: "isa-atende", root: URL(fileURLWithPath: "/tmp/isa"), workingDirectory: "packages/app", usesFVM: true)
        let target = Target(
            name: "field",
            flavor: "dev",
            entry: "lib/main_dev.dart",
            defines: ["ISA_FIELD_LOG": "true", "API_HOST": "api-dev"],
            extraArguments: ["--no-pub"],
            webPort: 8080
        )
        let command = FlutterCommandBuilder.run(project: project, target: target, device: iPhone)
        XCTAssertEqual(command.arguments, [
            "fvm", "flutter", "run", "--machine", "-d", "ABC-123",
            "--flavor", "dev",
            "-t", "lib/main_dev.dart",
            "--dart-define=API_HOST=api-dev",
            "--dart-define=ISA_FIELD_LOG=true",
            "--web-port", "8080",
            "--no-pub"
        ])
        XCTAssertEqual(command.workingDirectory.path, "/tmp/isa/packages/app")
    }

    func testInvocationOverrideReplacesFlutterExecutable() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"), usesFVM: true)
        let command = FlutterCommandBuilder.run(project: project, target: Target(name: "default"), device: iPhone, invocation: ["/bin/bash", "/tmp/fake.sh"])
        XCTAssertEqual(command.arguments, ["/bin/bash", "/tmp/fake.sh", "run", "--machine", "-d", "ABC-123"])
    }
}
