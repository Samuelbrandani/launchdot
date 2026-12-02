import SwiftUI

struct RestDotView: View {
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
            MoonView(phase: model.moonPhase, motion: model.moonMotion(highlighted: false))
                .frame(width: DotLayout.dotDiameter, height: DotLayout.dotDiameter)
                .offset(x: overshoot)
            if sessionCount > 1 {
                CountBadge(count: sessionCount)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.edge == .right ? .topLeading : .topTrailing)
                    .transition(.chrome(ChromeTransition.kind(for: .rest, reduceMotion: model.reduceMotion), anchor: .center))
            }
        }
        .frame(width: DotLayout.restSize.width, height: DotLayout.restSize.height, alignment: alignment)
        .contentShape(Rectangle())
        .onTapGesture { model.handle(.clicked) }
        .dotDrag(model)
    }
}
