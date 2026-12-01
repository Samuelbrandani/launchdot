import Foundation

extension URL {
    var canonicalFolder: URL {
        guard let resolved = realpath(path, nil) else {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }
}
