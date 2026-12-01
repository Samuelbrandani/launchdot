import Foundation

public struct FlutterSDK: Hashable, Sendable {
    public let invocation: [String]
    public let workingDirectory: URL

    public init(invocation: [String], workingDirectory: URL) {
        self.invocation = invocation
        self.workingDirectory = workingDirectory
    }
}

extension FlutterSDK {
    private static let flutterInvocation = ["flutter"]
    private static let fvmInvocation = ["fvm", "flutter"]
    private static let fvmDirectoryName = "fvm"
    private static let fvmVersionsDirectoryName = "versions"
    private static let flutterExecutablePath = "bin/flutter"

    public init(project: Project, home: URL, fvmHome: URL? = nil) {
        guard project.usesFVM else {
            self.init(invocation: Self.flutterInvocation, workingDirectory: home)
            return
        }
        let versions = (fvmHome ?? home.appendingPathComponent(Self.fvmDirectoryName, isDirectory: true))
            .appendingPathComponent(Self.fvmVersionsDirectoryName, isDirectory: true)
        if let version = FVMConfig.pinnedVersion(from: project.runDirectory, upTo: project.root) {
            let executable = versions
                .appendingPathComponent(version, isDirectory: true)
                .appendingPathComponent(Self.flutterExecutablePath)
            if FileManager.default.isExecutableFile(atPath: executable.path) {
                self.init(invocation: [executable.path], workingDirectory: home)
                return
            }
        }
        self.init(invocation: Self.fvmInvocation, workingDirectory: project.runDirectory)
    }
}
