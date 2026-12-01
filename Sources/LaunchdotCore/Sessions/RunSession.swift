import Foundation
import Observation

@MainActor
@Observable
public final class RunSession: Identifiable {
    public let id = UUID()
    public let project: Project
    public let target: Target
    public let device: Device
    public let startedAt = Date()
    public private(set) var status: RunStatus = .starting
    public private(set) var webURL: URL?
    public private(set) var lastReload: Duration?
    public private(set) var failureSummary: String?
    @ObservationIgnored public let log = SessionLog()
    @ObservationIgnored let handle: any RunHandle

    init(project: Project, target: Target, device: Device, handle: any RunHandle) {
        self.project = project
        self.target = target
        self.device = device
        self.handle = handle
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

    func apply(_ event: RunEvent) {
        switch event {
        case .log(let line):
            log.append(line)
        case .progress(let message):
            log.append(message)
            if status == .starting {
                status = .building
            }
        case .started(let url):
            webURL = url
            failureSummary = nil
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
