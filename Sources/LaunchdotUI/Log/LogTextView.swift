import AppKit
import LaunchdotCore
import SwiftUI

@MainActor
final class LogTextSurface {
    private static let fontSize: CGFloat = 11
    private static let followTolerance: CGFloat = 24

    private let font = NSFont(name: "JetBrainsMono-Regular", size: LogTextSurface.fontSize)
        ?? NSFont.monospacedSystemFont(ofSize: LogTextSurface.fontSize, weight: .regular)
    private let errorBackground = NSColor(srgbRed: 0xB8 / 255, green: 0x32 / 255, blue: 0x2F / 255, alpha: 0.28)
    private var lineLengths: [Int] = []
    weak var textView: NSTextView?
    weak var scrollView: NSScrollView?

    func clear() {
        guard let storage = textView?.textStorage else { return }
        storage.deleteCharacters(in: NSRange(location: 0, length: storage.length))
        lineLengths.removeAll(keepingCapacity: true)
    }

    func copyToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(textView?.string ?? "", forType: .string)
    }

    func apply(_ update: LogTailUpdate) {
        guard let textView, let storage = textView.textStorage else { return }
        let followTail = update.replace || isScrolledToEnd()
        storage.beginEditing()
        if update.replace {
            storage.deleteCharacters(in: NSRange(location: 0, length: storage.length))
            lineLengths.removeAll(keepingCapacity: true)
        } else if update.dropFromFront > 0 {
            let dropped = min(update.dropFromFront, lineLengths.count)
            let length = lineLengths.prefix(dropped).reduce(0, +)
            storage.deleteCharacters(in: NSRange(location: 0, length: length))
            lineLengths.removeFirst(dropped)
        }
        let appended = NSMutableAttributedString()
        for line in update.lines {
            let text = NSAttributedString(string: line.text + "\n", attributes: attributes(for: line.severity))
            appended.append(text)
            lineLengths.append(text.length)
        }
        storage.append(appended)
        storage.endEditing()
        if followTail {
            textView.scrollToEndOfDocument(nil)
        }
    }

    private func attributes(for severity: LogLineSeverity) -> [NSAttributedString.Key: Any] {
        switch severity {
        case .normal:
            return [.font: font, .foregroundColor: NSColor.labelColor]
        case .error:
            return [.font: font, .foregroundColor: NSColor.labelColor, .backgroundColor: errorBackground]
        }
    }

    private func isScrolledToEnd() -> Bool {
        guard let scrollView, let document = scrollView.documentView else { return true }
        return scrollView.contentView.bounds.maxY >= document.frame.maxY - Self.followTolerance
    }
}

struct LogTextView: NSViewRepresentable {
    let surface: LogTextSurface

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.textContainerInset = NSSize(width: 6, height: 6)
            surface.textView = textView
        }
        surface.scrollView = scrollView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}
