import LaunchdotCore
import SwiftUI

@MainActor
final class DiagnosticsModel: ObservableObject {
    @Published private(set) var reports: [ToolReport] = []
    @Published private(set) var isRefreshing = false
    private let environment: EnvironmentStore

    init(environment: EnvironmentStore) {
        self.environment = environment
    }

    func evaluate() {
        Task {
            let captured = await environment.current()
            reports = ToolDiagnostics.evaluate(environment: captured, files: FileManagerChecker())
        }
    }

    func recapture() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            try? await environment.refresh()
            let captured = await environment.current()
            reports = ToolDiagnostics.evaluate(environment: captured, files: FileManagerChecker())
            isRefreshing = false
        }
    }
}

struct DiagnosticsSettingsView: View {
    @StateObject private var model: DiagnosticsModel

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: DiagnosticsModel(environment: dependencies.environment))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List(model.reports, id: \.tool) { report in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: report.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(report.isAvailable ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(report.tool.title).font(.system(.headline, design: .monospaced))
                        if let path = report.resolvedPath {
                            Text(path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("Not found. Disables:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(report.disabledFeatures, id: \.self) { feature in
                                Text("• \(feature.title)").font(.caption)
                            }
                        }
                    }
                }
            }
            HStack {
                Button("Recheck") { model.evaluate() }
                Button("Reload Shell Environment") { model.recapture() }
                    .disabled(model.isRefreshing)
                if model.isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding()
        .onAppear { model.evaluate() }
    }
}
