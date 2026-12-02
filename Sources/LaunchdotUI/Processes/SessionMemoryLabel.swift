import LaunchdotCore
import SwiftUI

public struct SessionMemoryLabel: View {
    private let model: AppModel
    private let sessionID: UUID

    public init(model: AppModel, sessionID: UUID) {
        self.model = model
        self.sessionID = sessionID
    }

    public var body: some View {
        let bytes = model.processes.memory(forSession: sessionID)
        Text(bytes > 0 ? MemoryFormat.string(bytes) : "–")
            .font(.caption.monospacedDigit())
            .foregroundStyle(Palette.muted.color)
            .help("Resident memory of this session's processes")
            .accessibilityLabel(bytes > 0 ? "Memory \(MemoryFormat.string(bytes))" : "Memory unknown")
            .reportsProcessVisibility(model: model, role: .memoryLabel)
    }
}
