import LaunchdotCore
import SwiftUI

@MainActor
final class ProjectsSettingsModel: ObservableObject {
    @Published private(set) var entries: [DetectedProject] = []
    @Published private(set) var isScanning = false
    @Published private(set) var overrides: ProjectOverrides
    private let catalog: @MainActor () -> ProjectCatalog
    private let preferences: PreferencesStore
    private var listener: Task<Void, Never>?

    init(catalog: @escaping @MainActor () -> ProjectCatalog, preferences: PreferencesStore) {
        self.catalog = catalog
        self.preferences = preferences
        overrides = preferences.value(for: CorePreferences.projectOverrides)
    }

    var hiddenProjects: [HiddenProject] {
        overrides.hiddenProjects
    }

    func isRenamed(_ entry: DetectedProject) -> Bool {
        overrides.isRenamed(projectID: entry.id)
    }

    func rename(_ entry: DetectedProject, to name: String) async {
        await update { $0.rename(entry.project, to: name) }
    }

    func resetName(_ entry: DetectedProject) async {
        await update { $0.resetName(projectID: entry.id) }
    }

    func hide(_ entry: DetectedProject) async {
        await update { $0.hide(entry.project) }
    }

    func restore(_ hidden: HiddenProject) async {
        await update { $0.restore(projectID: hidden.id) }
    }

    private func update(_ change: (inout ProjectOverrides) -> Void) async {
        var updated = overrides
        change(&updated)
        overrides = updated
        preferences.set(updated, for: CorePreferences.projectOverrides)
        await catalog().setOverrides(updated)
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
    @State private var renaming: DetectedProject?
    @State private var draftName = ""
    @State private var hiding: DetectedProject?

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: ProjectsSettingsModel(
            catalog: dependencies.catalog,
            preferences: dependencies.model.preferences
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List {
                Section {
                    ForEach(model.entries, id: \.project.id) { entry in
                        projectRow(entry)
                    }
                }
                if !model.hiddenProjects.isEmpty {
                    Section("Hidden") {
                        ForEach(model.hiddenProjects) { hidden in
                            hiddenRow(hidden)
                        }
                    }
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
        .alert("Rename project", isPresented: isRenaming) {
            TextField("Name", text: $draftName)
            Button("Rename") {
                guard let entry = renaming else { return }
                let name = draftName
                Task { await model.rename(entry, to: name) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The new name is used in the panel, the CLI and MCP. Project files are not changed.")
        }
        .confirmationDialog(hidingTitle, isPresented: isHiding, titleVisibility: .visible) {
            Button("Hide", role: .destructive) {
                guard let entry = hiding else { return }
                Task { await model.hide(entry) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Launchdot stops listing it. Nothing is deleted from disk, and you can restore it under Hidden.")
        }
    }

    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private var isHiding: Binding<Bool> {
        Binding(get: { hiding != nil }, set: { if !$0 { hiding = nil } })
    }

    private var hidingTitle: String {
        "Hide \(hiding?.project.name ?? "project")?"
    }

    private func startRenaming(_ entry: DetectedProject) {
        draftName = entry.project.name
        renaming = entry
    }

    private func projectRow(_ entry: DetectedProject) -> some View {
        HStack(alignment: .center, spacing: 8) {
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
            Spacer(minLength: 8)
            Button { startRenaming(entry) } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .help("Rename")
                .accessibilityLabel("Rename \(entry.project.name)")
            Button { hiding = entry } label: { Image(systemName: "eye.slash") }
                .buttonStyle(.borderless)
                .help("Hide from Launchdot")
                .accessibilityLabel("Hide \(entry.project.name)")
        }
        .contextMenu {
            Button("Rename…") { startRenaming(entry) }
            if model.isRenamed(entry) {
                Button("Reset Name") { Task { await model.resetName(entry) } }
            }
            Divider()
            Button("Hide from Launchdot…") { hiding = entry }
        }
    }

    private func hiddenRow(_ hidden: HiddenProject) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(hidden.name)
                Text(hidden.id)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Restore") { Task { await model.restore(hidden) } }
        }
    }
}
