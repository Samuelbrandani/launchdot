import SwiftUI

enum PanelSymbol: String {
    case chooser = "chevron.up.chevron.down"
}

struct PickerOption: Identifiable, Hashable {
    let id: String
    let label: String
}

struct PickerRow: View {
    let title: String
    let options: [PickerOption]
    let selectedID: String?
    let onSelect: (String) -> Void
    var onOpen: () -> Void = {}

    private var selectedLabel: String {
        options.first { $0.id == selectedID }?.label ?? "None"
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(Typography.font(.interface, size: 12))
                .foregroundStyle(Palette.muted.color)
                .frame(width: 56, alignment: .leading)
            Menu {
                ForEach(options) { option in
                    Button(option.label) { onSelect(option.id) }
                }
            } label: {
                HStack {
                    Text(selectedLabel)
                        .font(Typography.font(.interface, size: 13))
                        .foregroundStyle(Palette.moonlight.color)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: PanelSymbol.chooser.rawValue)
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.muted.color)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.moonlight.color.opacity(0.06)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .simultaneousGesture(TapGesture().onEnded { onOpen() })
        }
    }
}

struct RunSectionView: View {
    let model: AppModel

    private var targetOptions: [PickerOption] {
        let project = model.projects.first { $0.id == model.selection.projectID }
        return (project?.targets ?? []).map { PickerOption(id: $0.name, label: $0.name) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(PanelSection.run.title)
                .font(Typography.font(.display, size: 15, weight: .medium))
                .foregroundStyle(Palette.moonlight.color)
            if model.projects.isEmpty {
                Text("No projects found yet. Add a scan root in Settings.")
                    .font(Typography.font(.interface, size: 12))
                    .foregroundStyle(Palette.muted.color)
            } else {
                PickerRow(
                    title: "Project",
                    options: model.projects.map { PickerOption(id: $0.id, label: $0.project.name) },
                    selectedID: model.selection.projectID,
                    onSelect: model.selectProject
                )
                PickerRow(
                    title: "Target",
                    options: targetOptions,
                    selectedID: model.selection.targetName,
                    onSelect: model.selectTarget
                )
                PickerRow(
                    title: "Device",
                    options: model.devices.map { PickerOption(id: $0.id, label: $0.name) },
                    selectedID: model.selection.deviceID,
                    onSelect: model.selectDevice,
                    onOpen: model.refreshRunDevices
                )
                if let failure = model.commandDeviceFailure {
                    Text(failure)
                        .font(Typography.font(.mono, size: 11))
                        .foregroundStyle(Palette.eclipse.color)
                        .lineLimit(2)
                }
            }
            runButton
            if let message = model.lastErrorMessage {
                Text(message)
                    .font(Typography.font(.mono, size: 11))
                    .foregroundStyle(Palette.eclipse.color)
                    .lineLimit(3)
            }
        }
        .onAppear { model.refreshRunDevices() }
    }

    private var runButton: some View {
        let isEnabled = model.resolvedChoice != nil
        return Button {
            Task { await model.runSelected() }
        } label: {
            Label("Run", systemImage: PillSymbol.run.rawValue)
                .font(Typography.font(.interface, size: 13, weight: .semibold))
                .foregroundStyle(Palette.night.color)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.wax.color))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}
