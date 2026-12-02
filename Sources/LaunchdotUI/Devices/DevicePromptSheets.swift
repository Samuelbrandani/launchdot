import SwiftUI
import LaunchdotCore

struct DeepLinkSheet: View {
    private static let visibleHistory = 5

    let device: Device
    let history: [URL]
    let onOpen: (URL) -> Void
    let onCancel: () -> Void
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open deep link on \(device.name)")
                .font(.headline)
            TextField("myapp://path or https://…", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            if !history.isEmpty {
                Text("Recent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(history.prefix(Self.visibleHistory), id: \.self) { url in
                    Button(url.absoluteString) { onOpen(url) }
                        .buttonStyle(.link)
                        .lineLimit(1)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Open", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(DeepLinkInput.parse(text) == nil)
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func submit() {
        guard let url = DeepLinkInput.parse(text) else { return }
        onOpen(url)
    }
}

struct LocationSheet: View {
    private static let visibleHistory = 5

    let device: Device
    let history: [SavedLocation]
    let onSet: (SavedLocation) -> Void
    let onCancel: () -> Void
    @State private var latitude = ""
    @State private var longitude = ""

    private var entered: SavedLocation? {
        SavedLocation(latitudeText: latitude, longitudeText: longitude)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set location on \(device.name)")
                .font(.headline)
            HStack {
                TextField("Latitude", text: $latitude)
                TextField("Longitude", text: $longitude)
            }
            .textFieldStyle(.roundedBorder)
            if !history.isEmpty {
                Text("Recent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(history.prefix(Self.visibleHistory), id: \.self) { location in
                    Button(location.displayText) { onSet(location) }
                        .buttonStyle(.link)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Set") {
                    if let entered { onSet(entered) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(entered == nil)
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}
