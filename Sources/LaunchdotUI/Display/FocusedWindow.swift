import CoreGraphics
import Foundation

enum WindowListKey: String {
    case ownerPID = "kCGWindowOwnerPID"
    case layer = "kCGWindowLayer"
    case bounds = "kCGWindowBounds"
}

struct WindowListEntry: Equatable, Sendable {
    let ownerPID: Int32
    let layer: Int
    let bounds: CGRect

    init(ownerPID: Int32, layer: Int, bounds: CGRect) {
        self.ownerPID = ownerPID
        self.layer = layer
        self.bounds = bounds
    }

    init?(info: [String: Any]) {
        guard
            let pid = (info[WindowListKey.ownerPID.rawValue] as? NSNumber)?.int32Value,
            let layer = (info[WindowListKey.layer.rawValue] as? NSNumber)?.intValue,
            let boundsInfo = info[WindowListKey.bounds.rawValue] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary)
        else { return nil }
        self.init(ownerPID: pid, layer: layer, bounds: bounds)
    }
}

enum FocusedWindowFinder {
    private static let normalWindowLayer = 0

    static func frame(entries: [WindowListEntry], frontmostPID: Int32) -> CGRect? {
        entries.first {
            $0.ownerPID == frontmostPID && $0.layer == normalWindowLayer && $0.bounds.width > 0 && $0.bounds.height > 0
        }?.bounds
    }
}

enum CoordinateFlip {
    static func appKitRect(fromDisplayRect rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.minY - rect.height, width: rect.width, height: rect.height)
    }
}

enum SystemWindowList {
    static func entries() -> [WindowListEntry] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap(WindowListEntry.init(info:))
    }
}
