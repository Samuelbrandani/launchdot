import Foundation

public enum RunEvent: Equatable, Sendable {
    case log(String)
    case progress(String)
    case started(url: URL?)
    case reloaded(Duration)
    case failed(String)
    case exited(Int32)
}

public enum RunStatus: String, Sendable {
    case starting
    case building
    case running
    case reloading
    case stopped
    case failed

    public var isTerminal: Bool {
        self == .stopped || self == .failed
    }
}
