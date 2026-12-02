import LaunchdotCore
import SwiftUI

public struct ProcessesSectionView: View {
    private let model: AppModel

    @State private var portText = ""
    @State private var feedback: String?

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let warning = summary.warning {
                MemoryWarningBanner(warning: warning)
            }
            if groups.isEmpty {
                Text("No Flutter processes running")
                    .font(.callout)
                    .foregroundStyle(Palette.muted.color)
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(groups) { group in
                        groupView(group)
                    }
                }
            }
            freePortRow
        }
        .reportsProcessVisibility(model: model, role: .section)
    }

    private var summary: MemorySummary {
        model.processes.summary(
            physicalMemory: ProcessInfo.processInfo.physicalMemory,
            warningFraction: model.preferences.value(for: ProcessPreferences.memoryWarningFraction)
        )
    }

    private var groups: [ProcessGroup] {
        ProcessGrouping.groups(from: model.processes.processes, sessionOrder: model.sessions.sessions.map(\.id))
    }

    private var header: some View {
        HStack {
            Text("Processes")
                .font(.headline)
            Spacer()
            Text("Flutter total \(MemoryFormat.string(summary.flutterRelatedBytes))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.muted.color)
        }
    }

    private func groupView(_ group: ProcessGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title(for: group))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(MemoryFormat.string(group.residentBytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.muted.color)
            }
            ForEach(group.processes) { process in
                ProcessRowView(
                    process: process,
                    onStop: { Task { await model.processes.stop(process) } },
                    onFreePort: { port in freePort(port) }
                )
            }
        }
    }

    private var freePortRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField("Port", text: $portText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .onSubmit(freeTypedPort)
                Button("Free port", action: freeTypedPort)
                    .disabled(UInt16(portText) == nil)
            }
            if let feedback {
                Text(feedback)
                    .font(.caption)
                    .foregroundStyle(Palette.muted.color)
            }
        }
    }

    private func title(for group: ProcessGroup) -> String {
        guard let sessionID = group.ownerSessionID else { return "Not started by Launchdot" }
        guard let session = model.sessions.sessions.first(where: { $0.id == sessionID }) else { return "Session" }
        return "\(session.project.name) · \(session.target.name) · \(session.device.name)"
    }

    private func freeTypedPort() {
        guard let port = UInt16(portText) else { return }
        freePort(port)
    }

    private func freePort(_ port: UInt16) {
        Task {
            do {
                try await model.processes.freePort(port)
                feedback = "Port \(port) freed."
            } catch {
                feedback = error.localizedDescription
            }
        }
    }
}
