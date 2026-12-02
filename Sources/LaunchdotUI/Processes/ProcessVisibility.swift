import LaunchdotCore
import SwiftUI

enum ProcessVisibilityRole {
    case section
    case memoryLabel
}

private struct ProcessVisibility: ViewModifier {
    let model: AppModel
    let role: ProcessVisibilityRole

    @State private var onScreen = false
    @State private var reported = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                onScreen = true
                synchronize()
            }
            .onDisappear {
                onScreen = false
                synchronize()
            }
            .onChange(of: model.presentation) {
                synchronize()
            }
    }

    private func synchronize() {
        let shouldReport = onScreen && model.presentation == .panel
        guard shouldReport != reported else { return }
        reported = shouldReport
        switch role {
        case .section:
            model.processes.setVisible(shouldReport)
        case .memoryLabel:
            if shouldReport {
                model.processes.memoryLabelDidAppear()
            } else {
                model.processes.memoryLabelDidDisappear()
            }
        }
    }
}

extension View {
    func reportsProcessVisibility(model: AppModel, role: ProcessVisibilityRole) -> some View {
        modifier(ProcessVisibility(model: model, role: role))
    }
}
