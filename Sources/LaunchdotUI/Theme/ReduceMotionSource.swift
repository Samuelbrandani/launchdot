import AppKit

@MainActor
public protocol ReduceMotionSource: AnyObject {
    var isReduced: Bool { get }
    func observe(_ onChange: @escaping @MainActor (Bool) -> Void)
}

@MainActor
public final class WorkspaceReduceMotionSource: ReduceMotionSource {
    private let workspace: NSWorkspace
    private var observer: NSObjectProtocol?

    public init(workspace: NSWorkspace) {
        self.workspace = workspace
    }

    public var isReduced: Bool {
        workspace.accessibilityDisplayShouldReduceMotion
    }

    public func observe(_ onChange: @escaping @MainActor (Bool) -> Void) {
        if let observer {
            workspace.notificationCenter.removeObserver(observer)
        }
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                onChange(self.isReduced)
            }
        }
    }
}
