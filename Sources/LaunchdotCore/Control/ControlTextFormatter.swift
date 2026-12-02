import Foundation

public enum ControlTextFormatter {
    public static func render(_ response: ControlResponse, now: Date) -> String {
        switch response {
        case .projects(let projects):
            return table(
                headers: ["NAME", "PROVIDER", "TARGETS", "ROOT"],
                rows: projects.map { [$0.name, $0.provider.rawValue, $0.targets.joined(separator: ","), $0.root] },
                empty: "No projects."
            )
        case .devices(let devices):
            return table(
                headers: ["ID", "NAME", "PLATFORM", "KIND", "STATE"],
                rows: devices.map { [$0.id, $0.name, $0.platform.rawValue, $0.kind.rawValue, $0.state.rawValue] },
                empty: "No devices."
            )
        case .sessions(let sessions):
            return sessionTable(sessions, now: now)
        case .session(let session):
            return sessionTable([session], now: now)
        case .reloaded(let reload):
            let label = reload.kind == .reload ? "Hot reload" : "Hot restart"
            return "\(label) in \(reload.durationMilliseconds) ms"
        case .log(let log):
            return log.lines.joined(separator: "\n")
        case .file(let file):
            return file.path
        case .done(let message):
            return message.message
        case .failure(let error):
            return "error: " + error.renderedMessage
        }
    }

    static func uptime(seconds: Int) -> String {
        let clamped = max(seconds, 0)
        if clamped < 60 { return "\(clamped)s" }
        if clamped < 3_600 { return "\(clamped / 60)m" }
        return "\(clamped / 3_600)h \((clamped % 3_600) / 60)m"
    }

    private static func sessionTable(_ sessions: [SessionSummary], now: Date) -> String {
        let nowSeconds = Int(now.timeIntervalSince1970)
        return table(
            headers: [" ID", "STATE", "PROJECT", "TARGET", "DEVICE", "UPTIME", "RELOAD"],
            rows: sessions.map { session in
                [
                    (session.isActive ? "*" : " ") + String(session.id.prefix(8)),
                    session.state.rawValue,
                    session.project,
                    session.target,
                    session.deviceName,
                    uptime(seconds: nowSeconds - session.startedAtEpochSeconds),
                    session.lastReloadMilliseconds.map { "\($0)ms" } ?? "-"
                ]
            },
            empty: "No sessions."
        )
    }

    static func table(headers: [String], rows: [[String]], empty: String) -> String {
        guard !rows.isEmpty else { return empty }
        let all = [headers] + rows
        let widths = headers.indices.map { column in all.map { $0[column].count }.max() ?? 0 }
        return all.map { row in
            row.enumerated().map { index, cell in
                index == row.count - 1 ? cell : cell.padding(toLength: widths[index], withPad: " ", startingAt: 0)
            }.joined(separator: "  ")
        }.joined(separator: "\n")
    }
}
