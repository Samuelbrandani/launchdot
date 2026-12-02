import SwiftUI

extension ChromeInsets {
    func edgeInsets(edge: ScreenEdge) -> EdgeInsets {
        EdgeInsets(
            top: vertical,
            leading: edge == .right ? innerSide : screenSide,
            bottom: vertical,
            trailing: edge == .right ? screenSide : innerSide
        )
    }
}
