import AppKit

public protocol ClipboardWriting: Sendable {
    func copyFile(_ url: URL)
    func copyText(_ text: String)
}

public struct PasteboardClipboard: ClipboardWriting {
    public init() {}

    public func copyFile(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
    }

    public func copyText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
