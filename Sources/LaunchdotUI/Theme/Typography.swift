import AppKit
import CoreText
import SwiftUI

public enum FontFamily: CaseIterable, Sendable {
    case display
    case interface
    case mono

    var familyName: String {
        switch self {
        case .display: return "Space Grotesk"
        case .interface: return "Inter"
        case .mono: return "JetBrains Mono"
        }
    }
}

public enum TextStyle: CaseIterable, Sendable {
    case panelTitle
    case sectionTitle
    case pillTitle
    case body
    case label
    case button
    case badge
    case metric
    case rowMetric
    case log

    public var family: FontFamily {
        switch self {
        case .panelTitle, .sectionTitle: return .display
        case .pillTitle, .body, .label, .button, .badge: return .interface
        case .metric, .rowMetric, .log: return .mono
        }
    }

    public var size: CGFloat {
        switch self {
        case .panelTitle: return 17
        case .pillTitle, .button: return 15
        case .sectionTitle, .body: return 14
        case .metric: return 13
        case .label, .badge, .rowMetric: return 12
        case .log: return 11
        }
    }

    public var weight: Font.Weight {
        switch self {
        case .panelTitle: return .bold
        case .pillTitle, .button, .badge: return .semibold
        case .sectionTitle: return .medium
        case .body, .label, .metric, .rowMetric, .log: return .regular
        }
    }
}

public enum SystemFontDesign: Equatable, Sendable {
    case standard
    case monospaced
}

public enum FontResolution: Equatable, Sendable {
    case bundled(family: String)
    case system(SystemFontDesign)
}

public enum FontResolver {
    public static func resolve(_ family: FontFamily, installedFamilies: Set<String>) -> FontResolution {
        if installedFamilies.contains(family.familyName) {
            return .bundled(family: family.familyName)
        }
        return .system(family == .mono ? .monospaced : .standard)
    }
}

enum FontFileExtension: String, CaseIterable {
    case ttf
    case otf
}

@MainActor
public enum FontRegistry {
    public static func registerBundled(in bundle: Bundle = .main) {
        for fileExtension in FontFileExtension.allCases {
            let urls = bundle.urls(forResourcesWithExtension: fileExtension.rawValue, subdirectory: nil) ?? []
            for url in urls {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        Typography.resetCache()
    }
}

@MainActor
public enum Typography {
    private static var cache: [FontFamily: FontResolution] = [:]

    static func resetCache() {
        cache.removeAll()
    }

    public static func font(_ family: FontFamily, size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch resolution(for: family) {
        case .bundled(let name):
            return .custom(name, size: size).weight(weight)
        case .system(let design):
            return .system(size: size, weight: weight, design: design == .monospaced ? .monospaced : .default)
        }
    }

    public static func font(_ style: TextStyle) -> Font {
        font(style.family, size: style.size, weight: style.weight)
    }

    private static func resolution(for family: FontFamily) -> FontResolution {
        if let cached = cache[family] { return cached }
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        let resolved = FontResolver.resolve(family, installedFamilies: installed)
        cache[family] = resolved
        return resolved
    }
}
