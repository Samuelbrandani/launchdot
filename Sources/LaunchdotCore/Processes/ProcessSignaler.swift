import Darwin

public enum ProcessSignal: Sendable {
    case terminate
    case kill

    var number: Int32 {
        switch self {
        case .terminate: SIGTERM
        case .kill: SIGKILL
        }
    }
}

public protocol ProcessSignaler: Sendable {
    func send(_ signal: ProcessSignal, to pid: Int32) -> Bool
    func isAlive(_ pid: Int32) -> Bool
}

public struct SystemProcessSignaler: ProcessSignaler {
    private static let existenceProbe: Int32 = 0

    public init() {}

    public func send(_ signal: ProcessSignal, to pid: Int32) -> Bool {
        Darwin.kill(pid, signal.number) == 0
    }

    public func isAlive(_ pid: Int32) -> Bool {
        Darwin.kill(pid, Self.existenceProbe) == 0 || errno == EPERM
    }
}
