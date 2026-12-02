import SwiftUI

struct ChromeSurface<SurfaceShape: Shape>: ViewModifier {
    let shape: SurfaceShape
    let opacity: Double
    let shadow: ShadowToken
    let openEdge: ScreenEdge?

    func body(content: Content) -> some View {
        content
            .background(shape.fill(SurfacePalette.chrome.color(opacity: opacity)))
            .clipShape(shape)
            .overlay(border)
            .compositingGroup()
            .shadow(color: Palette.shadow.color(opacity: shadow.opacity), radius: shadow.swiftUIRadius, x: 0, y: shadow.offsetY)
    }

    @ViewBuilder
    private var border: some View {
        let stroke = shape.stroke(SurfacePalette.chromeBorder.color, lineWidth: ChromeMetrics.borderWidth)
        switch openEdge {
        case .right?:
            stroke.padding(.trailing, -ChromeMetrics.borderWidth)
        case .left?:
            stroke.padding(.leading, -ChromeMetrics.borderWidth)
        case nil:
            stroke
        }
    }
}

extension View {
    func chromeSurface<SurfaceShape: Shape>(
        _ shape: SurfaceShape,
        opacity: Double,
        shadow: ShadowToken,
        openEdge: ScreenEdge? = nil
    ) -> some View {
        modifier(ChromeSurface(shape: shape, opacity: opacity, shadow: shadow, openEdge: openEdge))
    }
}
