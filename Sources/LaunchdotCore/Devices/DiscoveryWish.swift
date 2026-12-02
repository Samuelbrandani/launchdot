import Foundation

public struct DiscoveryWish: Equatable, Sendable {
    public let panelOpen: Bool
    public let project: Project?

    public init(panelOpen: Bool, project: Project?) {
        self.panelOpen = panelOpen
        self.project = project
    }

    public func sdk(home: URL) -> FlutterSDK? {
        guard panelOpen, let project, project.provider == .flutter else { return nil }
        return FlutterSDK(project: project, home: home)
    }
}
