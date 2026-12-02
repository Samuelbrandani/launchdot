import Foundation

extension CommandProvider {
    public static func provider(forRoot root: URL, block: ProjectBlock?, environment: [String: String]) -> CommandProvider? {
        if let block {
            return block.command.map { CommandProvider(config: $0, environment: environment) }
        }
        guard let preset = PresetDetector.preset(at: root) else { return nil }
        return CommandProvider(config: CommandProviderConfig(preset: preset), environment: environment)
    }
}
