import Foundation
import Observation

@MainActor
@Observable
public final class RunSession: Identifiable {
    public let id: UUID
    public let project: Project
    public let target: Target
    public let device: Device
    public let startedAt = Date()
    public let logFileURL: URL?
    public private(set) var status: RunStatus = .starting
    public private(set) var webURL: URL?
    public private(set) var lastReload: Duration?
    public private(set) var failureSummary: String?
    public private(set) var stopRequested = false
    public private(set) var progressSteps = 0

    public var buildProgress: Double? {
        status == .building ? BuildProgress.fraction(steps: progressSteps) : nil
    }
    @ObservationIgnored public let log = SessionLog()
    @ObservationIgnored let handle: any RunHandle

    init(id: UUID = UUID(), project: Project, target: Target, device: Device, handle: any RunHandle, logFileURL: URL? = nil) {
        self.id = id
        self.project = project
        self.target = target
        self.device = device
        self.handle = handle
        self.logFileURL = logFileURL
    }

    func matches(project: Project, target: Target, device: Device) -> Bool {
        self.project == project && self.target == target && self.device.id == device.id
    }

    func markReloading() {
        if status == .running {
            status = .reloading
        }
    }

    func markReloadFailed() {
        if status == .reloading {
            status = .running
        }
    }

    func markStopRequested() {
        stopRequested = true
    }

    func apply(_ event: RunEvent) {
        applyBatch([event])
    }

    @discardableResult
    func applyBatch(_ events: [RunEvent]) -> [NotificationKind] {
        var lines: [String] = []
        var triggered: [NotificationKind] = []
        for event in events {
            let previous = status
            if let line = event.logLine {
                lines.append(line)
            }
            applyStatus(of: event)
            if let kind = NotificationTrigger.kind(for: event, previousStatus: previous, userRequestedStop: stopRequested) {
                triggered.append(kind)
            }
        }
        log.append(contentsOf: lines)
        return triggered
    }

    private func applyStatus(of event: RunEvent) {
        switch event {
        case .log:
            break
        case .progress:
            if status == .starting {
                status = .building
            }
            if status == .building {
                progressSteps += 1
            }
        case .started(let url):
            webURL = url
            failureSummary = nil
            progressSteps = 0
            status = .running
        case .reloaded(let duration):
            lastReload = duration
            failureSummary = nil
            status = .running
        case .failed(let summary):
            failureSummary = summary
            status = .failed
        case .exited:
            if status != .failed {
                status = .stopped
            }
        }
    }
}
