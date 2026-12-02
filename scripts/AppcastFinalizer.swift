import Foundation

let releaseBaseURL = "https://github.com/Samuelbrandani/launchdot/releases/download"
let betaChannelName = "beta"
let channelElementName = "sparkle:channel"
let archivePattern = try NSRegularExpression(pattern: #"^Launchdot-(.+)\.dmg$"#)

func version(fromArchive fileName: String) -> String? {
    let range = NSRange(fileName.startIndex..., in: fileName)
    guard let match = archivePattern.firstMatch(in: fileName, range: range),
          let versionRange = Range(match.range(at: 1), in: fileName) else {
        return nil
    }
    return String(fileName[versionRange])
}

func finalize(item: XMLElement) {
    guard let enclosure = item.elements(forName: "enclosure").first,
          let urlAttribute = enclosure.attribute(forName: "url"),
          let rawURL = urlAttribute.stringValue,
          let fileName = rawURL.split(separator: "/").last.map(String.init),
          let version = version(fromArchive: fileName) else {
        return
    }
    urlAttribute.stringValue = "\(releaseBaseURL)/v\(version)/\(fileName)"
    guard version.contains("-"), item.elements(forName: channelElementName).isEmpty else {
        return
    }
    item.addChild(XMLElement(name: channelElementName, stringValue: betaChannelName))
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: AppcastFinalizer.swift <appcast.xml>\n".utf8))
    exit(64)
}

let appcastURL = URL(fileURLWithPath: CommandLine.arguments[1])
let document = try XMLDocument(contentsOf: appcastURL, options: [.nodePreserveWhitespace])
let items = document.rootElement()?.elements(forName: "channel").first?.elements(forName: "item") ?? []
items.forEach(finalize(item:))
try document.xmlData(options: [.nodePrettyPrint]).write(to: appcastURL)
