import Foundation

public struct SavedLocation: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public init?(latitudeText: String, longitudeText: String) {
        guard
            let latitude = Self.number(latitudeText),
            let longitude = Self.number(longitudeText),
            (-90.0...90.0).contains(latitude),
            (-180.0...180.0).contains(longitude)
        else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }

    public var displayText: String {
        "\(CoordinateFormatting.string(latitude)), \(CoordinateFormatting.string(longitude))"
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }
}

public enum DeepLinkInput {
    public static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty else { return nil }
        return url
    }
}

public struct ProjectActionHistory: Codable, Equatable, Sendable {
    public static let limit = 20
    public static let empty = ProjectActionHistory(deepLinks: [], locations: [])

    public private(set) var deepLinks: [URL]
    public private(set) var locations: [SavedLocation]

    public init(deepLinks: [URL], locations: [SavedLocation]) {
        self.deepLinks = deepLinks
        self.locations = locations
    }

    public mutating func record(deepLink url: URL) {
        deepLinks.removeAll { $0 == url }
        deepLinks.insert(url, at: 0)
        deepLinks = Array(deepLinks.prefix(Self.limit))
    }

    public mutating func record(location: SavedLocation) {
        locations.removeAll { $0 == location }
        locations.insert(location, at: 0)
        locations = Array(locations.prefix(Self.limit))
    }
}
