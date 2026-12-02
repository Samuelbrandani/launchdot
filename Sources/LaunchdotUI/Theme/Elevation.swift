import CoreGraphics

public struct ShadowToken: Equatable, Sendable {
    public static let pill = ShadowToken(offsetY: 12, blur: 32, opacity: 0.45)
    public static let panel = ShadowToken(offsetY: 24, blur: 60, opacity: 0.5)

    public let offsetY: CGFloat
    public let blur: CGFloat
    public let opacity: Double

    public var verticalReach: CGFloat {
        blur + offsetY
    }

    public var swiftUIRadius: CGFloat {
        blur / 2
    }
}

public enum Radius {
    public static let pill: CGFloat = 26
    public static let panel: CGFloat = 18
    public static let control: CGFloat = 10
    public static let compactControl: CGFloat = 7
    public static let field: CGFloat = 9
    public static let primaryButton: CGFloat = 11
    public static let row: CGFloat = 10
}

public enum ChromeMetrics {
    public static let controlSide: CGFloat = 36
    public static let compactControlSide: CGFloat = 24
    public static let fieldHeight: CGFloat = 36
    public static let primaryButtonHeight: CGFloat = 44
    public static let panelPadding: CGFloat = 18
    public static let panelSpacing: CGFloat = 14
    public static let pillSpacing: CGFloat = 12
    public static let pillInnerPadding: CGFloat = 16
    public static let pillEdgePadding: CGFloat = 18
    public static let pillMoonSide: CGFloat = 14
    public static let rowMoonSide: CGFloat = 10
    public static let rowGap: CGFloat = 10
    public static let rowSpacing: CGFloat = 6
    public static let rowVerticalPadding: CGFloat = 10
    public static let rowHorizontalPadding: CGFloat = 12
    public static let fieldLabelSpacing: CGFloat = 4
    public static let fieldHorizontalPadding: CGFloat = 10
    public static let inlineSpacing: CGFloat = 8
    public static let badgeHeight: CGFloat = 18
    public static let badgeHorizontalPadding: CGFloat = 7
    public static let footerHeight: CGFloat = 36
    public static let borderWidth: CGFloat = 1
    public static let disabledOpacity = 0.35
}
