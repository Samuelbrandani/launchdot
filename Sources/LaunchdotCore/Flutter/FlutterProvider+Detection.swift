import Foundation

extension FlutterProvider: ProjectDetector {
    public func detect(at root: URL) async -> DetectedProject? {
        FlutterProjectDetector().detect(at: root)
    }
}
