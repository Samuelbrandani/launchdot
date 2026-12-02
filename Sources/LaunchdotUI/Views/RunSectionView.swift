import SwiftUI

enum PanelSymbol: String {
    case chooser = "chevron.up.chevron.down"
}

struct PickerOption: Identifiable, Hashable {
    let id: String
    let label: String
}

struct PickerField: View {
    let title: String
    let options: [PickerOption]
    let selectedID: String?
    let onSelect: (String) -> Void
    var onOpen: () -> Void = {}

    private var selectedLabel: String {
        options.first { $0.id == selectedID }?.label ?? "None"
    }

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ChromeMetrics.fieldLabelSpacing) {
            Text(title)
                .font(Typography.font(.label))
                .foregroundStyle(Palette.muted.color)
            Menu {
                ForEach(options) { option in
                    Button(option.label) { onSelect(option.id) }
                }
            } label: {
                HStack(spacing: ChromeMetrics.inlineSpacing) {
                    Text(selectedLabel)
                        .font(Typography.font(.body))
                        .foregroundStyle(Palette.moonlight.color)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: PanelSymbol.chooser.rawValue)
                        .font(Typography.font(.label))
                        .foregroundStyle(Palette.muted.color)
                }
                .padding(.horizontal, ChromeMetrics.fieldHorizontalPadding)
                .frame(height: ChromeMetrics.fieldHeight)
                .background(fieldShape.fill(SurfacePalette.control.color))
                .overlay(fieldShape.stroke(SurfacePalette.controlBorder.color, lineWidth: ChromeMetrics.borderWidth))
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
        VStack(alignment: .leading, spacing: ChromeMetrics.panelSpacing) {
            if model.projects.isEmpty {
                Text("No projects found yet. Add a scan root in Settings.")
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.muted.color)
            } else {
                PickerField(
                    title: "Project",
                    options: model.projects.map { PickerOption(id: $0.id, label: $0.project.name) },
                    selectedID: model.selection.projectID,
                    onSelect: model.selectProject
                )
                HStack(alignment: .top, spacing: ChromeMetrics.inlineSpacing) {
                    PickerField(
                        title: "Target",
                        options: targetOptions,
                        selectedID: model.selection.targetName,
                        onSelect: model.selectTarget
                    )
                    .frame(maxWidth: .infinity)
                    PickerField(
                        title: "Device",
                        options: model.devices.map { PickerOption(id: $0.id, label: $0.name) },
                        selectedID: model.selection.deviceID,
                        onSelect: model.selectDevice,
                        onOpen: model.refreshRunDevices
                    )
                    .frame(maxWidth: .infinity)
                }
                if let failure = model.commandDeviceFailure {
                    Text(failure)
                        .font(Typography.font(.log))
                        .foregroundStyle(Palette.eclipse.color)
                        .lineLimit(2)
                }
            }
            runButton
            if let message = model.lastErrorMessage {
                Text(message)
                    .font(Typography.font(.log))
                    .foregroundStyle(Palette.eclipse.color)
                    .lineLimit(3)
            }
        }
        .onAppear { model.refreshRunDevices() }
    }

    private var runButton: some View {
        Button {
            Task { await model.runSelected() }
        } label: {
            Label("Run", systemImage: PillSymbol.run.rawValue)
                .font(Typography.font(.button))
        }
        .buttonStyle(.chrome(.primary, shape: .wide))
        .disabled(model.resolvedChoice == nil)
    }
}
