import LaunchdotCore
import SwiftUI

public struct CLIInstallSection: View {
    private let installer: CLIInstaller
    private let searchPath: String
    @State private var status: CLIInstallStatus
    @State private var failureMessage: String?

    public init(installer: CLIInstaller, searchPath: String) {
        self.installer = installer
        self.searchPath = searchPath
        _status = State(initialValue: installer.status())
    }

    public var body: some View {
        Section("Command line") {
            LabeledContent("launchdot") {
                Text(statusText)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button(status == .installed ? "Reinstall" : "Install in ~/.local/bin") {
                    perform { _ = try installer.install() }
                }
                .disabled(!installer.isHelperAvailable)
                if status == .installed {
                    Button("Remove") {
                        perform { try installer.uninstall() }
                    }
                }
            }
            if status == .installed && !installer.isInstallDirectoryOnPath(searchPath) {
                Text("~/.local/bin is not on your PATH. Add it to your shell profile:\nexport PATH=\"$HOME/.local/bin:$PATH\"")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let failureMessage {
                Text(failureMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var statusText: String {
        switch status {
        case .notInstalled: return installer.isHelperAvailable ? "Not installed" : "Not bundled with this build"
        case .installed: return "Installed"
        case .pointsElsewhere(let url): return "Linked to \(url.path)"
        case .blockedByFile: return "A file named launchdot already exists"
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            failureMessage = nil
        } catch {
            failureMessage = error.localizedDescription
        }
        status = installer.status()
    }
}
