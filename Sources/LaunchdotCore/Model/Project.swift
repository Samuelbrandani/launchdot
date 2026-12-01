import Foundation

public struct Project: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let root: URL
    public let workingDirectory: String?
    public let provider: ProviderKind
    public let usesFVM: Bool

    public init(
        name: String,
        root: URL,
        workingDirectory: String? = nil,
        provider: ProviderKind = .flutter,
        usesFVM: Bool = false
    ) {
        self.name = name
        self.root = root
        self.workingDirectory = workingDirectory
        self.provider = provider
        self.usesFVM = usesFVM
    }

    public var id: String { runDirectory.path }

    public var runDirectory: URL {
        guard let workingDirectory else { return root }
        return root.appendingPathComponent(workingDirectory, isDirectory: true)
    }
}
