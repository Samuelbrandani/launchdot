import Foundation

extension UpdateChannel {
    public static let betaSparkleChannelName = "beta"

    public var sparkleChannels: Set<String> {
        switch self {
        case .stable: []
        case .beta: [Self.betaSparkleChannelName]
        }
    }
}
