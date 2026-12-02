import XCTest
@testable import LaunchdotCore

final class JavaHomeResolverTests: XCTestCase {
    private let studioJBR = "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
    private let userStudioJBR = "/Users/dev/Applications/Android Studio.app/Contents/jbr/Contents/Home"
    private let oldJDK = "/Library/Java/JavaVirtualMachines/jdk-11.jdk/Contents/Home"
    private let newJDK = "/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home"

    private func resolver(_ releases: [String: String]) -> JavaHomeResolver {
        JavaHomeResolver(readRelease: { home in releases[home] })
    }

    private func release(_ version: String) -> String {
        "IMPLEMENTOR=\"JetBrains s.r.o.\"\nJAVA_VERSION=\"\(version)\"\nOS_NAME=\"Darwin\"\n"
    }

    func testKeepsAJavaHomeThatIsAlreadyNewEnough() {
        let environment = ["JAVA_HOME": newJDK, "HOME": "/Users/dev"]
        let resolved = resolver([newJDK: release("21.0.2"), studioJBR: release("21.0.10")]).environment(for: environment)
        XCTAssertEqual(resolved["JAVA_HOME"], newJDK)
    }

    func testReplacesAnOldJavaHomeWithAndroidStudiosRuntime() {
        let environment = ["JAVA_HOME": oldJDK, "HOME": "/Users/dev"]
        let resolved = resolver([oldJDK: release("11.0.19"), studioJBR: release("21.0.10")]).environment(for: environment)
        XCTAssertEqual(resolved["JAVA_HOME"], studioJBR)
    }

    func testFindsAndroidStudioInTheUserApplicationsFolder() {
        let resolved = resolver([userStudioJBR: release("17.0.11")]).environment(for: ["HOME": "/Users/dev"])
        XCTAssertEqual(resolved["JAVA_HOME"], userStudioJBR)
    }

    func testLeavesTheEnvironmentAloneWhenNoNewRuntimeExists() {
        let environment = ["JAVA_HOME": oldJDK, "HOME": "/Users/dev", "PATH": "/usr/bin"]
        XCTAssertEqual(resolver([oldJDK: release("11.0.19")]).environment(for: environment), environment)
    }

    func testReadsLegacyAndModernVersionStrings() {
        XCTAssertEqual(JavaHomeResolver.majorVersion(inRelease: release("1.8.0_371")), 8)
        XCTAssertEqual(JavaHomeResolver.majorVersion(inRelease: release("17.0.11")), 17)
        XCTAssertEqual(JavaHomeResolver.majorVersion(inRelease: release("21")), 21)
        XCTAssertNil(JavaHomeResolver.majorVersion(inRelease: "OS_NAME=\"Darwin\""))
    }

    func testAvdManagerClientRunsItsToolsWithTheResolvedJavaHome() {
        let client = AvdManagerClient(
            environment: ["JAVA_HOME": oldJDK, "HOME": "/Users/dev"],
            runner: ScriptedCommandRunner { _ in .success() },
            locator: .fake,
            javaHome: resolver([oldJDK: release("11.0.19"), studioJBR: release("21.0.10")])
        )
        XCTAssertEqual(client.environment["JAVA_HOME"], studioJBR)
    }
}
