import Foundation

private struct InfoPlist: Decodable {
    let bundleIdentifier: String

    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier = "CFBundleIdentifier"
    }
}

struct AppInspector: Sendable {
    private static let infoPlistFileName = "Info.plist"
    private static let ipaPayloadDirectory = "Payload"
    private static let appBundleExtension = "app"
    private static let unzipWildcardCharacters: Set<Character> = ["\\", "*", "?", "["]

    let invoker: ToolInvoker

    func identifier(of artifact: AppArtifact) async throws -> String {
        switch artifact.kind {
        case .app:
            guard let data = try? Data(contentsOf: artifact.url.appendingPathComponent(Self.infoPlistFileName)) else {
                throw DeviceActionError.malformedOutput(Self.infoPlistFileName)
            }
            return try Self.bundleIdentifier(fromPropertyList: data)
        case .ipa:
            let listing = try await invoker.run(.unzip, ["-Z1", artifact.url.path])
            let entry = try Self.ipaInfoPlistEntry(in: listing.text)
            let output = try await invoker.run(.unzip, ["-p", artifact.url.path, Self.escapedForUnzip(entry)])
            return try Self.bundleIdentifier(fromPropertyList: output.standardOutput)
        case .apk:
            let output = try await invoker.run(.aapt2, ["dump", "packagename", artifact.url.path])
            return try Self.packageName(from: output.text)
        case .aab:
            let output = try await invoker.run(.bundletool, ["dump", "manifest", "--bundle=\(artifact.url.path)", "--xpath=/manifest/@package"])
            return try Self.packageName(from: output.text)
        }
    }

    private static func ipaInfoPlistEntry(in listing: String) throws -> String {
        let matches = listing
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter(isTopLevelAppInfoPlist)
        guard matches.count == 1, let entry = matches.first else {
            throw DeviceActionError.malformedOutput(infoPlistFileName)
        }
        return entry
    }

    private static func isTopLevelAppInfoPlist(_ entry: String) -> Bool {
        let components = entry.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 3 else { return false }
        let bundle = components[1]
        return components[0] == ipaPayloadDirectory
            && components[2] == infoPlistFileName
            && bundle.hasSuffix(".\(appBundleExtension)")
            && bundle.count > appBundleExtension.count + 1
    }

    private static func escapedForUnzip(_ entry: String) -> String {
        entry.reduce(into: "") { result, character in
            if unzipWildcardCharacters.contains(character) { result.append("\\") }
            result.append(character)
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
