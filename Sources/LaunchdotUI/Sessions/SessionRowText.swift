enum SessionRowText {
    static func title(deviceName: String) -> String {
        deviceName
    }

    static func subtitle(projectName: String, targetName: String) -> String {
        "\(projectName) · \(targetName)"
    }
}
