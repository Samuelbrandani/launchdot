import AppKit
import LaunchdotCore
import SwiftUI

extension ShortcutModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        var result: ShortcutModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        self = result
    }
}

final class RecorderControl: NSView {
    var shortcut: Shortcut? {
        didSet { needsDisplay = true }
    }
    var onChange: ((Shortcut?) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?
    private var windowObservers: [NSObjectProtocol] = []
    private var isRecording = false {
        didSet {
            needsDisplay = true
            guard isRecording != oldValue else { return }
            onRecordingChanged?(isRecording)
        }
    }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 150, height: 24)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        isRecording = false
        removeWindowObservers()
        guard let newWindow else { return }
        let center = NotificationCenter.default
        for name in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification] {
            let observer = center.addObserver(forName: name, object: newWindow, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancelRecording() }
            }
            windowObservers.append(observer)
        }
    }

    private func removeWindowObservers() {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers.removeAll()
    }

    private func cancelRecording() {
        guard isRecording else { return }
        finishRecording()
    }

    func stopRecording() {
        isRecording = false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return false }
        handle(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        handle(event)
    }

    private func finishRecording() {
        isRecording = false
        window?.makeFirstResponder(nil)
    }

    private func handle(_ event: NSEvent) {
        let code = UInt32(event.keyCode)
        if code == KeyCode.escape {
            finishRecording()
            return
        }
        if code == KeyCode.delete || code == KeyCode.forwardDelete {
            onChange?(nil)
            finishRecording()
            return
        }
        let candidate = Shortcut(keyCode: code, modifiers: ShortcutModifiers(event.modifierFlags))
        guard candidate.isValidGlobalBinding else {
            NSSound.beep()
            return
        }
        onChange?(candidate)
        finishRecording()
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 2 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if isRecording {
            text = "Type shortcut"
            color = .secondaryLabelColor
        } else if let shortcut {
            text = ShortcutFormatter.string(for: shortcut)
            color = .labelColor
        } else {
            text = "Not set"
            color = .tertiaryLabelColor
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: color
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let origin = NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }
}

struct ShortcutRecorderView: NSViewRepresentable {
    let shortcut: Shortcut?
    let onRecordingChanged: (Bool) -> Void
    let onChange: (Shortcut?) -> Void

    func makeNSView(context: Context) -> RecorderControl {
        let control = RecorderControl()
        control.shortcut = shortcut
        control.onChange = onChange
        control.onRecordingChanged = onRecordingChanged
        return control
    }

    func updateNSView(_ control: RecorderControl, context: Context) {
        control.shortcut = shortcut
        control.onChange = onChange
        control.onRecordingChanged = onRecordingChanged
    }

    static func dismantleNSView(_ control: RecorderControl, coordinator: ()) {
        control.stopRecording()
    }
}
