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

    var body: some View {
        Color.clear
            .overlay(alignment: alignment) { dot }
            .overlay(alignment: alignment) { panel }
            .animation(.easeOut(duration: DotLayout.contentAnimationDuration), value: model.presentation)
            .installDropTarget(model: model)
    }

    @ViewBuilder
    private var dot: some View {
        switch model.presentation {
        case .rest:
            RestDotView(model: model)
                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: anchor)))
        case .pill:
            PillView(model: model)
                .padding(DotLayout.insets(for: .pill).edgeInsets(edge: model.edge))
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: anchor)))
        case .panel:
            EmptyView()
        }
    }

    @ViewBuilder
    private var panel: some View {
        if model.isPanelMounted || isPanelVisible {
            PanelView(model: model)
                .frame(width: DotLayout.panelSize.width, height: DotLayout.panelSize.height)
                .padding(DotLayout.insets(for: .panel).edgeInsets(edge: model.edge))
                .opacity(isPanelVisible ? 1 : 0)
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
