import AppKit
import SwiftUI

struct IdentifyLabelView: View {
    let number: Int
    let screen: ScreenDescriptor

    var body: some View {
        VStack(spacing: 6) {
            Text("\(number)")
                .font(Typography.font(.display, size: 64, weight: .medium))
                .foregroundStyle(Palette.wax.color)
            Text(screen.name)
                .font(Typography.font(.interface, size: 16, weight: .medium))
                .foregroundStyle(Palette.moonlight.color)
            Text(screen.resolutionLabel)
                .font(Typography.font(.mono, size: 12))
                .foregroundStyle(Palette.muted.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.night.color.opacity(0.92)))
    }
}

@MainActor
final class IdentifyOverlay {
    private static let labelSize = CGSize(width: 320, height: 180)
    private static let visibleDuration: Duration = .seconds(2)

    private var windows: [NSPanel] = []
    private var closeTask: Task<Void, Never>?

    func show(for screens: [ScreenDescriptor]) {
        dismiss()
        for (index, screen) in screens.enumerated() {
            let frame = CGRect(
                x: screen.frame.midX - Self.labelSize.width / 2,
                y: screen.frame.midY - Self.labelSize.height / 2,
                width: Self.labelSize.width,
                height: Self.labelSize.height
            )
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.contentView = NSHostingView(rootView: IdentifyLabelView(number: index + 1, screen: screen))
            panel.orderFrontRegardless()
            windows.append(panel)
        }
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.visibleDuration)
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        closeTask?.cancel()
        closeTask = nil
        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()
    }
}
