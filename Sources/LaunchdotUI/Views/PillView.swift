import SwiftUI

enum PillSymbol: String {
    case reload = "bolt.fill"
    case restart = "arrow.clockwise"
    case stop = "stop.fill"
    case run = "play.fill"
}

struct PillIconButton: View {
    let symbol: PillSymbol
    let enabled: Bool
    var tint: Color = Palette.moonlight.color
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol.rawValue)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Palette.moonlight.color.opacity(isHovering && enabled ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .onHover { isHovering = $0 }
    }
}

struct PillView: View {
    let model: AppModel

    private var content: PillContent {
        model.pillContent
    }

    private var shape: UnevenRoundedRectangle {
        let inner = DotLayout.pillSize.height / 2
        if model.edge == .right {
            return UnevenRoundedRectangle(topLeadingRadius: inner, bottomLeadingRadius: inner, bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)
        }
        return UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: inner, topTrailingRadius: inner, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 4) {
            label
            controls
        }
        .padding(.horizontal, 10)
        .frame(width: DotLayout.pillSize.width, height: DotLayout.pillSize.height)
        .background(shape.fill(Palette.night.color))
        .overlay(shape.stroke(Palette.muted.color.opacity(0.25), lineWidth: 1))
    }

    private var label: some View {
        HStack(spacing: 8) {
            MoonView(phase: model.moonPhase, edge: model.edge, animationsActive: model.isDotOnVisibleDisplay)
                .frame(width: 16, height: 16)
            Text(content.title)
                .font(Typography.font(.interface, size: 12, weight: .medium))
                .foregroundStyle(Palette.moonlight.color)
                .lineLimit(1)
                .truncationMode(.tail)
            if let reloadText = content.reloadText {
                HStack(spacing: 2) {
                    Image(systemName: PillSymbol.reload.rawValue)
                    Text(reloadText)
                }
                .font(Typography.font(.mono, size: 11))
                .foregroundStyle(Palette.muted.color)
            }
            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.handle(.clicked) }
        .dotDrag(model)
    }

    private var controls: some View {
        HStack(spacing: 2) {
            if content.mode == .session {
                PillIconButton(symbol: .reload, enabled: content.canReload) {
                    Task { await model.reloadActive() }
                }
                PillIconButton(symbol: .restart, enabled: content.canReload) {
                    Task { await model.restartActive() }
                }
                PillIconButton(symbol: .stop, enabled: content.canStop) {
                    Task { await model.stopActive() }
                }
            }
            if content.showsRun {
                PillIconButton(symbol: .run, enabled: true, tint: Palette.wax.color) {
                    Task { await model.runLast() }
                }
            }
        }
    }
}
