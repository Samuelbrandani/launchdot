import Foundation

public enum AdbParser {
    private static let deviceListHeader = "List of devices attached"
    private static let okLine = "OK"
    private static let errorPrefix = "Error:"
    private static let successMarker = "Success"
    private static let failureOpening = "Failure ["

    private enum Field: String {
        case model
        case product
        case transportID = "transport_id"
    }

    public static func devices(from text: String) -> [AdbDevice] {
        let lines = text.split(whereSeparator: \.isNewline).map { String($0) }
        guard let headerIndex = lines.firstIndex(where: { $0.hasPrefix(deviceListHeader) }) else { return [] }
        return lines[(headerIndex + 1)...].compactMap(device(from:))
    }

    public static func avdName(from text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != okLine }
    }

    public static func checkActivityStart(_ text: String) throws {
        guard let errorLine = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(errorPrefix) }) else { return }
        let message = errorLine.dropFirst(errorPrefix.count).trimmingCharacters(in: .whitespaces)
        throw DeviceActionError.rejected(message)
    }

    public static func checkInstall(_ text: String) throws {
        if let range = text.range(of: failureOpening) {
            let remainder = text[range.upperBound...]
            let reason = remainder.lastIndex(of: "]").map { String(remainder[..<$0]) } ?? String(remainder)
            throw DeviceActionError.rejected(reason.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard text.contains(successMarker) else {
            throw DeviceActionError.rejected(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private static func device(from line: String) -> AdbDevice? {
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 2 else { return nil }
        var properties: [Field: String] = [:]
        for token in tokens.dropFirst(2) {
            guard let separator = token.firstIndex(of: ":"), let field = Field(rawValue: String(token[..<separator])) else { continue }
            properties[field] = String(token[token.index(after: separator)...])
        }
        return AdbDevice(
            serial: tokens[0],
            state: AdbDeviceState(adbValue: tokens[1]),
            model: properties[.model],
            product: properties[.product],
            transportID: properties[.transportID]
        )
    }
}
