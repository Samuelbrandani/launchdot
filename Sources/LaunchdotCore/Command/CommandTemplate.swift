import Foundation

public enum CommandTemplate {
    public static let defaultWebPort = 5173

    private enum Placeholder: String {
        case device = "{device}"
        case port = "{port}"
    }

    public static func render(_ template: String, device: Device, port: Int?) -> String {
        template
            .replacingOccurrences(of: Placeholder.device.rawValue, with: ShellQuoting.quote(device.id))
            .replacingOccurrences(of: Placeholder.port.rawValue, with: String(port ?? defaultWebPort))
    }
}
