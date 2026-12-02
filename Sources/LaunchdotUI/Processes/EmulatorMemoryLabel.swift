import LaunchdotCore
import SwiftUI

public struct EmulatorMemoryLabel: View {
    private let model: AppModel
    private let avdName: String

    public init(model: AppModel, avdName: String) {
        self.model = model
        self.avdName = avdName
    }

    public var body: some View {
        let bytes = model.processes.memory(forAvd: avdName)
        Text(bytes.map(MemoryFormat.string) ?? "–")
            .font(.caption.monospacedDigit())
            .foregroundStyle(Palette.muted.color)
            .help("Resident memory of this emulator")
            .accessibilityLabel(bytes.map { "Memory \(MemoryFormat.string($0))" } ?? "Memory unknown")
            .reportsProcessVisibility(model: model, role: .memoryLabel)
    }
}
