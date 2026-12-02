import AppKit
import UniformTypeIdentifiers

@MainActor
enum OpenPanels {
    private static let buildExtensions = ["apk", "aab", "app", "ipa"]

    static func chooseFolder(startingAt directory: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = directory
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseBuild() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = buildExtensions.compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
