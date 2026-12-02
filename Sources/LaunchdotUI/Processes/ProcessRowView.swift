import AppKit
import LaunchdotCore
import SwiftUI

struct ProcessRowView: View {
    let process: ManagedProcess
    let onStop: () -> Void
    let onFreePort: (UInt16) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: process.kind.symbolName)
                .frame(width: 16)
                .foregroundStyle(Palette.muted.color)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(process.kind.title)
                        .font(.callout.weight(.medium))
                    Text("PID \(process.id)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.muted.color)
                }
                Text(process.command)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Palette.muted.color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(process.command)
                if !process.listeningPorts.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(process.listeningPorts, id: \.self) { port in
                            Button(":\(port)") { onFreePort(port) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .help("Free port \(port)")
                                .accessibilityLabel("Free port \(port)")
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(MemoryFormat.string(process.residentBytes))
                    .font(.callout.monospacedDigit())
                Text(UptimeFormat.string(since: process.startedAt, now: .now))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.muted.color)
            }
            Button(action: copyPID) {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Copy PID")
            .accessibilityLabel("Copy PID \(process.id)")
            Button(action: onStop) {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(.borderless)
            .help("Stop (SIGTERM, then SIGKILL after 5 s)")
            .accessibilityLabel("Stop process \(process.id)")
        }
    }

    private func copyPID() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(process.id), forType: .string)
    }
}
