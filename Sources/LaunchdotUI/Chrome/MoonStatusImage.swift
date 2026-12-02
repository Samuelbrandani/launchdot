import AppKit

@MainActor
enum MoonStatusImage {
    static let side: CGFloat = 18
    static let moonRadius: CGFloat = 8
    static let templateRimAlpha: CGFloat = 0.35
    private static var cache: [MoonGlyph: NSImage] = [:]

    static func image(for glyph: MoonGlyph) -> NSImage {
        if let cached = cache[glyph] {
            return cached
        }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return true }
            draw(glyph, in: rect, context: context)
            return true
        }
        image.isTemplate = glyph.isTemplate
        image.accessibilityDescription = glyph.accessibilityLabel
        cache[glyph] = image
        return image
    }

    private static func draw(_ glyph: MoonGlyph, in rect: CGRect, context: CGContext) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let disc = CGRect(x: center.x - moonRadius, y: center.y - moonRadius, width: moonRadius * 2, height: moonRadius * 2)
        let rimWidth = MoonGeometry.rimWidth(radius: moonRadius)
        let ink = Palette.night
        switch glyph {
        case .halfMoon:
            let cut = CGPoint(x: center.x + moonRadius / 2, y: center.y)
            context.setFillColor(ink.cgColor)
            context.addPath(MoonGeometry.litPath(illumination: 0.5, radius: moonRadius, center: cut, on: .right))
            context.fillPath()
        case .crescent:
            context.setStrokeColor(ink.cgColor(alpha: templateRimAlpha))
            context.setLineWidth(rimWidth)
            context.strokeEllipse(in: disc.insetBy(dx: rimWidth / 2, dy: rimWidth / 2))
            context.setFillColor(ink.cgColor)
            context.addPath(MoonGeometry.litPath(illumination: MoonStyle.indeterminateIllumination, radius: moonRadius, center: center))
            context.fillPath()
        case .disc:
            context.setFillColor(ink.cgColor)
            context.fillEllipse(in: disc)
        case .alert:
            context.setFillColor(Palette.eclipse.cgColor)
            context.fillEllipse(in: disc)
            context.setStrokeColor(MoonPalette.bloodRim.cgColor)
            context.setLineWidth(rimWidth)
            context.strokeEllipse(in: disc.insetBy(dx: rimWidth / 2, dy: rimWidth / 2))
        }
    }
}
