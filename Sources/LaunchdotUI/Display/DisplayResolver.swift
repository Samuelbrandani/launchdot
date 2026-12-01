import CoreGraphics

public struct PlacementContext: Equatable, Sendable {
    public let pointerDisplayUUID: String?
    public let focusedDisplayUUID: String?

    public init(pointerDisplayUUID: String?, focusedDisplayUUID: String?) {
        self.pointerDisplayUUID = pointerDisplayUUID
        self.focusedDisplayUUID = focusedDisplayUUID
    }
}

public struct ResolvedDisplay: Equatable, Sendable {
    public let screen: ScreenDescriptor
    public let requestedUUID: String?
    public let isFallback: Bool

    public init(screen: ScreenDescriptor, requestedUUID: String?, isFallback: Bool) {
        self.screen = screen
        self.requestedUUID = requestedUUID
        self.isFallback = isFallback
    }
}

public enum DisplayResolver {
    public static func resolve(_ placement: DisplayPlacement, screens: [ScreenDescriptor], context: PlacementContext) -> ResolvedDisplay? {
        guard let main = mainScreen(in: screens) else { return nil }
        switch placement {
        case .specific(let uuid):
            if let match = screen(uuid: uuid, in: screens) {
                return ResolvedDisplay(screen: match, requestedUUID: uuid, isFallback: false)
            }
            return ResolvedDisplay(screen: main, requestedUUID: uuid, isFallback: true)
        case .main:
            return ResolvedDisplay(screen: main, requestedUUID: nil, isFallback: false)
        case .mouse:
            let match = screen(uuid: context.pointerDisplayUUID, in: screens) ?? main
            return ResolvedDisplay(screen: match, requestedUUID: nil, isFallback: false)
        case .focusedWindow:
            let match = screen(uuid: context.focusedDisplayUUID, in: screens) ?? main
            return ResolvedDisplay(screen: match, requestedUUID: nil, isFallback: false)
        }
    }

    public static func mainScreen(in screens: [ScreenDescriptor]) -> ScreenDescriptor? {
        screens.first { $0.isMain } ?? screens.first
    }

    public static func screen(uuid: String?, in screens: [ScreenDescriptor]) -> ScreenDescriptor? {
        guard let uuid else { return nil }
        return screens.first { $0.uuid == uuid }
    }

    public static func screen(containing point: CGPoint, in screens: [ScreenDescriptor]) -> ScreenDescriptor? {
        screens.first { $0.frame.contains(point) }
    }

    public static func screen(mostOverlapping rect: CGRect, in screens: [ScreenDescriptor]) -> ScreenDescriptor? {
        var best: (screen: ScreenDescriptor, area: CGFloat)?
        for screen in screens {
            let overlap = screen.frame.intersection(rect)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) {
                best = (screen, area)
            }
        }
        return best?.screen
    }
}

public enum DisplayStatus {
    public static func message(for resolved: ResolvedDisplay, requestedName: String?) -> String? {
        guard resolved.isFallback else { return nil }
        return "\(requestedName ?? "Selected display") not connected — showing on \(resolved.screen.name)"
    }
}
