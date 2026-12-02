import Foundation

public enum ProviderRouterError: Error, Equatable, Sendable {
    case invalidConfiguration(projectName: String, reason: String)
    case noCommandConfiguration(projectName: String)
}

extension ProviderRouterError: LocalizedError, CustomStringConvertible {
    public var errorDescription: String? {
        description
    }

    public var description: String {
        switch self {
        case .invalidConfiguration(let projectName, let reason):
            return "\(ConfigLoader.fileName) of \(projectName) cannot be read: \(reason)"
        case .noCommandConfiguration(let projectName):
            return "\(projectName) has nothing to run. Add a provider: command block with run: or preset: to \(ConfigLoader.fileName)."
        }
    }
}

public struct ProviderRouter: Sendable {
    public static var detectors: [any ProjectDetector] {
        [
            FlutterProvider(environment: [:]),
            CommandProvider(config: CommandProviderConfig(), environment: [:])
        ]
    }

    private let environment: @Sendable () async -> [String: String]

    public init(environment: @escaping @Sendable () async -> [String: String]) {
        self.environment = environment
    }

    public func provider(for project: Project) async throws -> any Provider {
        switch project.provider {
        case .flutter:
            return FlutterProvider(environment: await environment())
        case .command:
            return try await commandProvider(for: project)
        }
    }

    public func commandDevices(for project: Project) async throws -> [Device] {
        switch project.provider {
        case .flutter:
            return []
        case .command:
            return try await commandProvider(for: project).listDevices(in: project.runDirectory)
        }
    }

    private func commandProvider(for project: Project) async throws -> CommandProvider {
        let block = try Self.commandBlock(for: project)
        let resolvedEnvironment = await environment()
        guard let provider = CommandProvider.provider(
            forRoot: project.root,
            block: block,
            environment: resolvedEnvironment
        ) else {
            throw ProviderRouterError.noCommandConfiguration(projectName: project.name)
        }
        return provider
    }

    static func commandBlock(for project: Project) throws -> ProjectBlock? {
        let config: LaunchdotConfig?
        do {
            config = try ConfigLoader.load(at: project.root)
        } catch {
            let reason = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            throw ProviderRouterError.invalidConfiguration(projectName: project.name, reason: reason)
        }
        guard let config else { return nil }
        let derived = ConfigLoader.projects(from: config, root: project.root)
        guard let match = zip(config.blocks, derived).first(where: { $0.1.project.id == project.id }) else {
            throw ProviderRouterError.noCommandConfiguration(projectName: project.name)
        }
        return match.0
    }
}
