import LaunchdotCore
import SwiftUI

@MainActor
final class ProjectsSettingsModel: ObservableObject {
    @Published private(set) var entries: [DetectedProject] = []
    @Published private(set) var isScanning = false
    private let catalog: @MainActor () -> ProjectCatalog
    private let preferences: PreferencesStore
    private var listener: Task<Void, Never>?

    init(catalog: @escaping @MainActor () -> ProjectCatalog, preferences: PreferencesStore) {
        self.catalog = catalog
        self.preferences = preferences
    }

    func start() {
        listener?.cancel()
        let catalog = catalog()
        listener = Task {
            entries = await catalog.entries
            for await list in await catalog.updates() {
                entries = list
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        let catalog = catalog()
        Task {
            await catalog.scan()
            isScanning = false
        }
    }

    func addFolder(_ url: URL) {
        let current = preferences.value(for: CorePreferences.extraProjects)
        preferences.set(ScanSettings.adding(url, to: current), for: CorePreferences.extraProjects)
        let catalog = catalog()
        Task {
            await catalog.add(folder: url)
        }
    }
}

struct ProjectsSettingsView: View {
    @StateObject private var model: ProjectsSettingsModel

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: ProjectsSettingsModel(
            catalog: dependencies.catalog,
            preferences: dependencies.model.preferences
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List(model.entries, id: \.project.id) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.project.name).font(.headline)
                    Text(entry.project.root.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(entry.targets.count) target\(entry.targets.count == 1 ? "" : "s") · \(entry.source.rawValue)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Add Folder…") {
                    if let url = FolderPicker.pick(message: "Choose a project folder") {
                        model.addFolder(url)
                    }
                }
                Button("Rescan") { model.rescan() }
                    .disabled(model.isScanning)
                if model.isScanning {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Text("\(model.entries.count) projects").foregroundStyle(.secondary)
            }
        }
        .padding()
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}
