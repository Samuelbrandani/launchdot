import SwiftUI

public struct PressFeedback: Equatable, Sendable {
    public static let pressedScale: CGFloat = 0.92
    public static let pressedBrightness = 0.08
    public static let hoverBrightness = 0.04

    public let scale: CGFloat
    public let brightness: Double

    public static func resolve(isPressed: Bool, isHovering: Bool, reduceMotion: Bool) -> PressFeedback {
        let brightness = isPressed ? pressedBrightness : (isHovering ? hoverBrightness : 0)
        return PressFeedback(scale: isPressed && !reduceMotion ? pressedScale : 1, brightness: brightness)
    }
}

public enum ChromeButtonRole: Sendable {
    case control
    case primary
    case quiet

    var fill: HexColor {
        switch self {
        case .control: return SurfacePalette.control
        case .primary: return Palette.moonlight
        case .quiet: return SurfacePalette.row
        }
    }

    var foreground: HexColor {
        switch self {
        case .control: return Palette.moonlight
        case .primary: return Palette.night
        case .quiet: return Palette.muted
        }
    }
}

public enum ChromeButtonShape: Sendable {
    case icon
    case compact
    case wide

    var radius: CGFloat {
        switch self {
        case .icon: return Radius.control
        case .compact: return Radius.compactControl
        case .wide: return Radius.primaryButton
        }
    }

    var side: CGFloat? {
        switch self {
        case .icon: return ChromeMetrics.controlSide
        case .compact: return ChromeMetrics.compactControlSide
        case .wide: return nil
        }
    }

    var height: CGFloat {
        side ?? ChromeMetrics.primaryButtonHeight
    }
}

struct ChromeButtonStyle: ButtonStyle {
    let role: ChromeButtonRole
    let shape: ChromeButtonShape

    func makeBody(configuration: Configuration) -> some View {
        ChromeButtonBody(configuration: configuration, role: role, shape: shape)
    }
}

extension ButtonStyle where Self == ChromeButtonStyle {
    static func chrome(_ role: ChromeButtonRole, shape: ChromeButtonShape = .icon) -> ChromeButtonStyle {
        ChromeButtonStyle(role: role, shape: shape)
    }
}

private struct ChromeButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let role: ChromeButtonRole
    let shape: ChromeButtonShape

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: shape.radius, style: .continuous)
    }

    var body: some View {
        let feedback = PressFeedback.resolve(isPressed: configuration.isPressed, isHovering: isHovering && isEnabled, reduceMotion: reduceMotion)
        configuration.label
            .foregroundStyle(role.foreground.color)
            .frame(width: shape.side, height: shape.height)
            .frame(maxWidth: shape == .wide ? .infinity : nil)
            .background(outline.fill(role.fill.color))
            .contentShape(outline)
            .brightness(feedback.brightness)
            .scaleEffect(feedback.scale)
            .opacity(isEnabled ? 1 : ChromeMetrics.disabledOpacity)
            .animation(MotionPolicy.treatment(for: .press, reduceMotion: reduceMotion).animation, value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}
