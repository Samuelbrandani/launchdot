import Foundation
import Yams

struct PubspecDependency: Decodable {
    private enum CodingKeys: String, CodingKey {
        case sdk
    }

    let sdk: String?

    init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        sdk = try? container?.decodeIfPresent(String.self, forKey: .sdk)
    }
}

struct PubspecManifest: Decodable {
    private static let flutterDependencyName = "flutter"

    let name: String?
    let dependencies: [String: PubspecDependency]?

    static func parse(_ text: String) -> PubspecManifest? {
        try? YAMLDecoder().decode(PubspecManifest.self, from: text)
    }

    var dependsOnFlutter: Bool {
        dependencies?[Self.flutterDependencyName] != nil
    }
}
