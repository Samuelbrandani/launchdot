import AppKit
import ApplicationServices

@MainActor
protocol ScreenProviding: AnyObject {
    var primaryHeight: CGFloat { get }
    func current() -> [ScreenDescriptor]
}

enum ScreenDeviceKey: String {
    case screenNumber = "NSScreenNumber"

    var key: NSDeviceDescriptionKey {
        NSDeviceDescriptionKey(rawValue)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[ScreenDeviceKey.screenNumber.key] as? NSNumber)?.uint32Value
    }
}

enum DisplayUUID {
    static func string(for displayID: CGDirectDisplayID) -> String? {
        guard let reference = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, reference) as String?
    }
}

@MainActor
final class SystemScreenProvider: ScreenProviding {
    var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    func current() -> [ScreenDescriptor] {
        NSScreen.screens.compactMap(Self.descriptor(for:))
    }

    private static func descriptor(for screen: NSScreen) -> ScreenDescriptor? {
        guard let displayID = screen.displayID, let uuid = DisplayUUID.string(for: displayID) else { return nil }
        let mode = CGDisplayCopyDisplayMode(displayID)
        let scale = screen.backingScaleFactor
        return ScreenDescriptor(
            uuid: uuid,
            name: screen.localizedName,
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            isMain: displayID == CGMainDisplayID(),
            pixelWidth: mode?.pixelWidth ?? Int(screen.frame.width * scale),
            pixelHeight: mode?.pixelHeight ?? Int(screen.frame.height * scale)
        )
    }
}
