public enum ScreenEdge: String, Codable, Sendable {
    case left
    case right
}

public struct DotPosition: Codable, Hashable, Sendable {
    public static let `default` = DotPosition(edge: .right, verticalFraction: 0.5)

    public let edge: ScreenEdge
    public let verticalFraction: Double

    public init(edge: ScreenEdge, verticalFraction: Double) {
        self.edge = edge
        self.verticalFraction = verticalFraction
    }
}
