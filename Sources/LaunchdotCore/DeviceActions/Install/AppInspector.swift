import Foundation

private struct InfoPlist: Decodable {
    let bundleIdentifier: String

    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier = "CFBundleIdentifier"
    }
}

struct AppInspector: Sendable {
    private static let infoPlistFileName = "Info.plist"
    private static let ipaInfoPlistPattern = "Payload/*.app/Info.plist"

    let invoker: ToolInvoker

    func identifier(of artifact: AppArtifact) async throws -> String {
        switch artifact.kind {
        case .app:
            guard let data = try? Data(contentsOf: artifact.url.appendingPathComponent(Self.infoPlistFileName)) else {
                throw DeviceActionError.malformedOutput(Self.infoPlistFileName)
            }
            return try Self.bundleIdentifier(fromPropertyList: data)
        case .ipa:
            let output = try await invoker.run(.unzip, ["-p", artifact.url.path, Self.ipaInfoPlistPattern])
            return try Self.bundleIdentifier(fromPropertyList: output.standardOutput)
        case .apk:
            let output = try await invoker.run(.aapt2, ["dump", "packagename", artifact.url.path])
            return try Self.packageName(from: output.text)
        case .aab:
            let output = try await invoker.run(.bundletool, ["dump", "manifest", "--bundle=\(artifact.url.path)", "--xpath=/manifest/@package"])
            return try Self.packageName(from: output.text)
        }
    }

    private static func bundleIdentifier(fromPropertyList data: Data) throws -> String {
        guard let plist = try? PropertyListDecoder().decode(InfoPlist.self, from: data) else {
            throw DeviceActionError.malformedOutput(infoPlistFileName)
        }
        return plist.bundleIdentifier
    }

    private static func packageName(from text: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw DeviceActionError.malformedOutput("package name") }
        return name
    }
}
