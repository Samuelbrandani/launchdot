import AppKit
import SwiftUI

final class MoonNSView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override func makeBackingLayer() -> CALayer {
        MoonLayer()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func update(_ render: MoonRender) {
        (layer as? MoonLayer)?.render(render)
    }
}

struct MoonView: NSViewRepresentable {
    let phase: MoonPhase
    let motion: MoonMotionContext

    func makeNSView(context: Context) -> MoonNSView {
        MoonNSView()
    }

    func updateNSView(_ view: MoonNSView, context: Context) {
        view.update(MoonRender(phase: phase, motion: motion))
    }
}
