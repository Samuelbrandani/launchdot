import AppKit
import SwiftUI

final class MoonNSView: NSView {
    private var hasRendered = false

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

    func update(phase: MoonPhase, edge: ScreenEdge, animationsActive: Bool) {
        guard let moon = layer as? MoonLayer else { return }
        let style = MoonStyle.resolve(phase)
        moon.apply(style, facing: edge, animated: hasRendered)
        moon.setPulsing(style.glowsWhileActive && animationsActive)
        hasRendered = true
    }
}

struct MoonView: NSViewRepresentable {
    let phase: MoonPhase
    let edge: ScreenEdge
    let animationsActive: Bool

    func makeNSView(context: Context) -> MoonNSView {
        MoonNSView()
    }

    func updateNSView(_ view: MoonNSView, context: Context) {
        view.update(phase: phase, edge: edge, animationsActive: animationsActive)
    }
}
