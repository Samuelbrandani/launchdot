import Foundation

enum FVMResolver {
    static let configFileName = ".fvmrc"
    private static let ancestorLevels = 4

    static func hasConfig(near directory: URL) -> Bool {
        var current = directory
        for _ in 0...ancestorLevels {
            if FileManager.default.fileExists(atPath: current.appendingPathComponent(configFileName).path) {
                return true
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path {
                return false
            }
            current = parent
        }
        return false
    }
}
