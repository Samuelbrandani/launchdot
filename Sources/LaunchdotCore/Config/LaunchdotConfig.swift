import Foundation

public enum FVMSetting: Decodable, Equatable, Sendable {
    case auto
    case enabled
    case disabled

    private enum Keyword: String {
        case auto
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = flag ? .enabled : .disabled
            return
        }
        let text = try container.decode(String.self)
        guard Keyword(rawValue: text) != nil else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "fvm must be auto, true or false")
        }
        self = .auto
    }
}

public struct WebBlock: Decodable, Equatable, Sendable {
    public let port: Int?

    public init(port: Int? = nil) {
        self.port = port
    }
}

public struct TargetBlock: Decodable, Equatable, Sendable {
    public let flavor: String?
    public let entry: String?
    public let defines: [String: String]?
    public let args: [String]?
    public let webPort: Int?

    public init(
        flavor: String? = nil,
        entry: String? = nil,
        defines: [String: String]? = nil,
        args: [String]? = nil,
        webPort: Int? = nil
    ) {
        self.flavor = flavor
        self.entry = entry
        self.defines = defines
        self.args = args
        self.webPort = webPort
    }
}

public struct NamedTargetBlock: Equatable, Sendable {
    public let name: String
    public let block: TargetBlock

    public init(name: String, block: TargetBlock) {
        self.name = name
        self.block = block
    }
}

private struct DynamicKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}

private struct TargetBlockList: Decodable {
    let entries: [NamedTargetBlock]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        entries = try container.allKeys.map { key in
            let block = try container.decodeIfPresent(TargetBlock.self, forKey: key) ?? TargetBlock()
            return NamedTargetBlock(name: key.stringValue, block: block)
        }
    }
}

public struct ProjectBlock: Decodable, Equatable, Sendable {
    public let name: String?
    public let provider: ProviderKind?
    public let cwd: String?
    public let fvm: FVMSetting?
    public let web: WebBlock?
    public let targets: [NamedTargetBlock]
    public let command: CommandProviderConfig?

    private enum CodingKeys: String, CodingKey {
        case name, provider, cwd, fvm, web, targets
    }

    public init(
        name: String? = nil,
        provider: ProviderKind? = nil,
        cwd: String? = nil,
        fvm: FVMSetting? = nil,
        web: WebBlock? = nil,
        targets: [NamedTargetBlock] = [],
        command: CommandProviderConfig? = nil
    ) {
        self.name = name
        self.provider = provider
        self.cwd = cwd
        self.fvm = fvm
        self.web = web
        self.targets = targets
        self.command = command
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        provider = try container.decodeIfPresent(ProviderKind.self, forKey: .provider)
        cwd = try container.decodeIfPresent(String.self, forKey: .cwd)
        fvm = try container.decodeIfPresent(FVMSetting.self, forKey: .fvm)
        web = try container.decodeIfPresent(WebBlock.self, forKey: .web)
        targets = try container.decodeIfPresent(TargetBlockList.self, forKey: .targets)?.entries ?? []
        command = provider == .command ? try CommandProviderConfig(from: decoder) : nil
    }
}

public struct LaunchdotConfig: Decodable, Sendable {
    public let blocks: [ProjectBlock]

    private enum CodingKeys: String, CodingKey {
        case projects
    }

    public init(blocks: [ProjectBlock]) {
        self.blocks = blocks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.projects) else {
            blocks = [try ProjectBlock(from: decoder)]
            return
        }
        let listed = try container.decode([ProjectBlock].self, forKey: .projects)
        guard listed.allSatisfy({ $0.name != nil }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .projects,
                in: container,
                debugDescription: "every entry of projects needs a name"
            )
        }
        blocks = listed
    }
}
