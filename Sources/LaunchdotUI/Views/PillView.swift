import SwiftUI

enum PillSymbol: String {
    case reload = "bolt"
    case restart = "arrow.clockwise"
    case stop = "stop.fill"
    case run = "play.fill"

    var label: String {
        switch self {
        case .reload: return "Hot reload"
        case .restart: return "Hot restart"
        case .stop: return "Stop"
        case .run: return "Run last"
        }
    }
}

struct PillIconButton: View {
    let symbol: PillSymbol
    let enabled: Bool
    var role: ChromeButtonRole = .control
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol.rawValue)
                .font(Typography.font(.pillTitle))
        }
        .buttonStyle(.chrome(role))
        .disabled(!enabled)
        .help(symbol.label)
        .accessibilityLabel(symbol.label)
    }
}

struct PillView: View {
    let model: AppModel

    private var content: PillContent {
        model.pillContent
    }

    private var shape: UnevenRoundedRectangle {
        let radius = Radius.pill
        if model.edge == .right {
            return UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius, bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)
        }
        return UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: radius, topTrailingRadius: radius, style: .continuous)
    }

    var body: some View {
        HStack(spacing: ChromeMetrics.pillSpacing) {
            label
            controls
        }
        .padding(.leading, model.edge == .right ? ChromeMetrics.pillInnerPadding : ChromeMetrics.pillEdgePadding)
        .padding(.trailing, model.edge == .right ? ChromeMetrics.pillEdgePadding : ChromeMetrics.pillInnerPadding)
        .frame(width: DotLayout.pillSize.width, height: DotLayout.pillSize.height)
        .chromeSurface(shape, opacity: SurfaceOpacity.pill, shadow: .pill, openEdge: model.edge)
    }

    private var label: some View {
        HStack(spacing: ChromeMetrics.pillSpacing) {
            MoonView(phase: model.moonPhase, motion: model.moonMotion(highlighted: true))
                .frame(width: ChromeMetrics.pillMoonSide, height: ChromeMetrics.pillMoonSide)
            Text(content.title)
                .font(Typography.font(.pillTitle))
                .foregroundStyle(Palette.moonlight.color)
                .lineLimit(1)
                .truncationMode(.tail)
            if let reloadText = content.reloadText {
                Text(reloadText)
                    .font(Typography.font(.metric))
                    .foregroundStyle(Palette.muted.color)
                    .contentTransition(.numericText())
                    .animation(MotionPolicy.treatment(for: .valueChange, reduceMotion: model.reduceMotion).animation, value: reloadText)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.handle(.clicked) }
        .dotDrag(model)
    }

    private var controls: some View {
        HStack(spacing: ChromeMetrics.pillSpacing) {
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
                PillIconButton(symbol: .run, enabled: true, role: .primary) {
                    Task { await model.runLast() }
                }
            }
        }
    }
}
