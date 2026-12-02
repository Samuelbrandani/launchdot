extension RunEvent {
    var logLine: String? {
        switch self {
        case .log(let line): return line
        case .progress(let message): return message
        case .started, .reloaded, .failed, .exited: return nil
        }
    }

    var isUrgent: Bool {
        switch self {
        case .log, .progress: return false
        case .started, .reloaded, .failed, .exited: return true
        }
    }
}

extension RunStatus {
    public var isLive: Bool {
        switch self {
        case .starting, .building, .running, .reloading: return true
        case .stopped, .failed: return false
        }
    }

    public var canReload: Bool { self == .running }
}
