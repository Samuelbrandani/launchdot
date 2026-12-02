import SwiftUI

public struct InstallDropTarget: ViewModifier {
    private let model: AppModel
    @State private var isTargeted = false

    public init(model: AppModel) {
        self.model = model
    }

    public func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    Capsule()
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                model.receiveInstallDrop(urls)
            } isTargeted: { targeted in
                isTargeted = targeted
            }
    }
}

public extension View {
    func installDropTarget(model: AppModel) -> some View {
        modifier(InstallDropTarget(model: model))
    }
}
