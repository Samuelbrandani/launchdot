import AppKit

enum MoonStatusImage {
    private static let side: CGFloat = 18
    private static let eclipse = NSColor(red: 0xB8 / 255, green: 0x32 / 255, blue: 0x2F / 255, alpha: 1)

    static func image(for glyph: MoonGlyph) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return true }
            let circle = rect.insetBy(dx: 2, dy: 2)
            let ink = glyph == .alert ? eclipse : NSColor.black
            context.setFillColor(ink.cgColor)
            context.setStrokeColor(ink.cgColor)
            context.setLineWidth(1.4)

            switch glyph {
            case .halfMoon:
                context.strokeEllipse(in: circle)
                context.saveGState()
                context.clip(to: CGRect(x: circle.minX, y: circle.minY, width: circle.width / 2, height: circle.height))
                context.fillEllipse(in: circle)
                context.restoreGState()
            case .crescent:
                context.strokeEllipse(in: circle)
                context.saveGState()
                context.addEllipse(in: circle)
                context.clip()
                context.addRect(rect)
                context.addEllipse(in: circle.offsetBy(dx: circle.width * 0.35, dy: 0))
                context.clip(using: .evenOdd)
                context.fill(rect)
                context.restoreGState()
            case .disc, .alert:
                context.fillEllipse(in: circle)
            }
            return true
        }
        image.isTemplate = glyph.isTemplate
        return image
    }
}
