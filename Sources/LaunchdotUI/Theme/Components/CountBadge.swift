import SwiftUI

struct CountBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(Typography.font(.badge))
            .foregroundStyle(Palette.night.color)
            .padding(.horizontal, ChromeMetrics.badgeHorizontalPadding)
            .frame(minWidth: ChromeMetrics.badgeHeight, minHeight: ChromeMetrics.badgeHeight)
            .background(Capsule().fill(Palette.moonlight.color))
            .accessibilityLabel(PanelHeader.sessionCount(count))
    }
}
