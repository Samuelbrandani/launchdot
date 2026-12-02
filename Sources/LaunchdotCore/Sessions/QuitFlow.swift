import Foundation

public enum QuitChoice: Equatable, Sendable {
    case stopSessions
    case keepRunning
}

public enum QuitDecision: Equatable, Sendable {
    case terminateNow
    case ask(liveSessionCount: Int)
}

public enum QuitOutcome: Equatable, Sendable {
    case terminateNow
    case stopThenTerminate
}

public enum QuitPolicy {
    public static func decision(liveSessionCount: Int) -> QuitDecision {
        liveSessionCount == 0 ? .terminateNow : .ask(liveSessionCount: liveSessionCount)
    }

    public static func outcome(for choice: QuitChoice) -> QuitOutcome {
        switch choice {
        case .stopSessions: return .stopThenTerminate
        case .keepRunning: return .terminateNow
        }
    }
}

@MainActor
public protocol QuitPrompting {
    func choose(liveSessionCount: Int) -> QuitChoice
}

@MainActor
public final class QuitFlow {
    private let sessions: SessionStore
    private let prompt: any QuitPrompting

    public init(sessions: SessionStore, prompt: any QuitPrompting) {
        self.sessions = sessions
        self.prompt = prompt
    }

    public func begin(onStopped: @escaping @MainActor () -> Void) -> QuitOutcome {
        switch QuitPolicy.decision(liveSessionCount: sessions.liveSessions.count) {
        case .terminateNow:
            return .terminateNow
        case .ask(let count):
            let outcome = QuitPolicy.outcome(for: prompt.choose(liveSessionCount: count))
            if outcome == .stopThenTerminate {
                let sessions = sessions
                Task {
                    await sessions.stopAll()
                    onStopped()
                }
            }
            return outcome
        }
    }
}
