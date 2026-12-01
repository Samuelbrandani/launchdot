import SwiftUI

struct RestDotView: View {
    private static let badgeSize: CGFloat = 12

    let model: AppModel

    private var alignment: Alignment {
        model.edge == .right ? .trailing : .leading
    }

    private var overshoot: CGFloat {
        let half = DotLayout.dotDiameter / 2
        return model.edge == .right ? half : -half
    }

    private var sessionCount: Int {
        model.sessions.sessions.count
    }

    var body: some View {
        ZStack(alignment: alignment) {
            MoonView(phase: model.moonPhase, edge: model.edge, animationsActive: model.isDotOnVisibleDisplay)
                .frame(width: DotLayout.dotDiameter, height: DotLayout.dotDiameter)
                .offset(x: overshoot)
            if sessionCount > 1 {
                badge
            }
        }
        .frame(width: DotLayout.restSize.width, height: DotLayout.restSize.height, alignment: alignment)
        .contentShape(Rectangle())
        .onTapGesture { model.handle(.clicked) }
        .dotDrag(model)
    }

    private var badge: some View {
        Text("\(sessionCount)")
            .font(Typography.font(.mono, size: 8, weight: .bold))
            .foregroundStyle(Palette.night.color)
            .frame(width: Self.badgeSize, height: Self.badgeSize)
            .background(Circle().fill(Palette.moonlight.color))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.edge == .right ? .topLeading : .topTrailing)
    }
}
