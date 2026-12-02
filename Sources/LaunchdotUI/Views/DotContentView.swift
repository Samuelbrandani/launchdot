import SwiftUI

struct DotContentView: View {
    let model: AppModel

    private var alignment: Alignment {
        model.edge == .right ? .trailing : .leading
    }

    private var anchor: UnitPoint {
        model.edge == .right ? .trailing : .leading
    }

    private var isPanelVisible: Bool {
        model.presentation == .panel
    }

    private var presentationAnimation: Animation? {
        MotionPolicy.treatment(for: model.presentationMotion, reduceMotion: model.reduceMotion).animation
    }

    var body: some View {
        Color.clear
            .overlay(alignment: alignment) { dot }
            .overlay(alignment: alignment) { panel }
            .animation(presentationAnimation, value: model.presentation)
            .installDropTarget(model: model)
    }

    @ViewBuilder
    private var dot: some View {
        switch model.presentation {
        case .rest:
            RestDotView(model: model)
                .transition(.chrome(ChromeTransition.kind(for: .rest, reduceMotion: model.reduceMotion), anchor: anchor))
        case .pill:
            PillView(model: model)
                .padding(DotLayout.insets(for: .pill).edgeInsets(edge: model.edge))
                .transition(.chrome(ChromeTransition.kind(for: .pill, reduceMotion: model.reduceMotion), anchor: anchor))
        case .panel:
            EmptyView()
        }
    }

    @ViewBuilder
    private var panel: some View {
        if model.isPanelMounted || isPanelVisible {
            PanelView(model: model, isOpen: isPanelVisible)
                .frame(width: DotLayout.panelSize.width, height: DotLayout.panelSize.height)
                .opacity(isPanelVisible ? 1 : 0)
                .animation(PanelReveal.surfaceOpacityAnimation(isOpen: isPanelVisible, reduceMotion: model.reduceMotion), value: isPanelVisible)
                .padding(DotLayout.insets(for: .panel).edgeInsets(edge: model.edge))
                .allowsHitTesting(isPanelVisible)
                .accessibilityHidden(!isPanelVisible)
        }
    }
}

extension View {
    func dotDrag(_ model: AppModel) -> some View {
        gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in model.onDragChanged() }
                .onEnded { _ in model.onDragEnded() }
        )
    }
}
