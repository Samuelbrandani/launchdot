import CoreGraphics

public struct ScreenDescriptor: Identifiable, Hashable, Sendable {
    public let uuid: String
    public let name: String
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let isMain: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(uuid: String, name: String, frame: CGRect, visibleFrame: CGRect, isMain: Bool, pixelWidth: Int, pixelHeight: Int) {
        self.uuid = uuid
        self.name = name
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.isMain = isMain
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    public var id: String { uuid }

    public var resolutionLabel: String {
        "\(pixelWidth)×\(pixelHeight)"
    }

    public var displayLabel: String {
        "\(name) — \(resolutionLabel)"
    }
}
