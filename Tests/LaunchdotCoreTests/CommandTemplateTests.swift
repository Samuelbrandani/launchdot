import XCTest
@testable import LaunchdotCore

final class CommandTemplateTests: XCTestCase {
    private let iPhone = Device(id: "6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10", name: "iPhone", platform: .ios, kind: .simulator)

    func testSubstitutesDeviceId() {
        XCTAssertEqual(
            CommandTemplate.render("npx expo run:ios --device {device}", device: iPhone, port: nil),
            "npx expo run:ios --device 6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10"
        )
    }

    func testQuotesUnsafeDeviceId() {
        let odd = Device(id: "my phone's", name: "x", platform: .android, kind: .physical)
        XCTAssertEqual(CommandTemplate.render("run {device}", device: odd, port: nil), "run 'my phone'\\''s'")
    }

    func testSubstitutesPortWithDefault() {
        XCTAssertEqual(CommandTemplate.render("dev --port {port}", device: iPhone, port: 3000), "dev --port 3000")
        XCTAssertEqual(CommandTemplate.render("dev --port {port}", device: iPhone, port: nil), "dev --port 5173")
    }

    func testSubstitutesEveryOccurrence() {
        XCTAssertEqual(CommandTemplate.render("{device} {device}", device: Device(id: "a", name: "a", platform: .web, kind: .browser), port: nil), "a a")
    }

    func testShellQuotingEmptyAndSafe() {
        XCTAssertEqual(ShellQuoting.quote(""), "''")
        XCTAssertEqual(ShellQuoting.quote("emulator-5554"), "emulator-5554")
        XCTAssertEqual(ShellQuoting.quote("/Users/a b/x.sh"), "'/Users/a b/x.sh'")
    }
}
