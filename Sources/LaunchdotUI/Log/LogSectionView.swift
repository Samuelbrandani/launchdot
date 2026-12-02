import LaunchdotCore
import SwiftUI

private enum LogAction {
    case copy
    case openInTerminal

    var symbol: String {
        switch self {
        case .copy: return "doc.on.doc"
        case .openInTerminal: return "terminal"
        }
    }

    var help: String {
        switch self {
        case .copy: return "Copy log"
        case .openInTerminal: return "Open in terminal"
        }
    }
}

@MainActor
public struct LogSectionView: View {
    private static let minimumHeight: CGFloat = 160
    private static let maximumHeight: CGFloat = 280

    private let model: AppModel
    @State private var actions: SessionActions
    @State private var feed = LogFeed()
    @State private var surface = LogTextSurface()
    @State private var filterText = ""

    public init(model: AppModel) {
        self.model = model
        _actions = State(initialValue: SessionActions(model: model))
    }

    private var session: RunSession? {
        model.activeSession
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            LogTextView(surface: surface)
                .frame(minHeight: Self.minimumHeight, maxHeight: Self.maximumHeight)
                .clipShape(RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay {
                    if session == nil {
                        Text("No session selected")
                            .font(Typography.font(.label))
                            .foregroundStyle(Palette.muted.color)
                    }
                }
            if let error = actions.lastError {
                Text(error)
                    .font(Typography.font(.log))
                    .foregroundStyle(Palette.eclipse.color)
            }
        }
        .task(id: session?.id) { await follow() }
        .onChange(of: filterText) { _, newValue in feed.changeFilter(newValue) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            TextField("Filter", text: $filterText)
                .textFieldStyle(.roundedBorder)
                .font(Typography.font(.log))
            iconButton(.copy, enabled: session != nil) { surface.copyToPasteboard() }
            iconButton(.openInTerminal, enabled: session?.logFileURL != nil) {
                if let session { actions.openLog(session) }
            }
        }
    }

    private func follow() async {
        surface.clear()
        guard let session else { return }
        feed.onUpdate = { [surface] update in surface.apply(update) }
        await feed.run(log: session.log, filter: filterText)
    }

    private func iconButton(_ action: LogAction, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: action.symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(action.help)
        .accessibilityLabel(action.help)
    }
}
