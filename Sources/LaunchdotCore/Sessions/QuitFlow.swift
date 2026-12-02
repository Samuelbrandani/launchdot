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

    public static func outcome(for choice: QuitChoice, liveProviders: [ProviderKind]) -> QuitOutcome {
        liveProviders.contains { stops($0, on: choice) } ? .stopThenTerminate : .terminateNow
    }

    public static func stops(_ provider: ProviderKind, on choice: QuitChoice) -> Bool {
        switch choice {
        case .stopSessions: return true
        case .keepRunning: return !outlivesLaunchdot(provider)
        }
    }

    private static func outlivesLaunchdot(_ provider: ProviderKind) -> Bool {
        switch provider {
        case .flutter: return true
        case .command: return false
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
        let live = sessions.liveSessions
        switch QuitPolicy.decision(liveSessionCount: live.count) {
        case .terminateNow:
            return .terminateNow
        case .ask(let count):
            let choice = prompt.choose(liveSessionCount: count)
            let outcome = QuitPolicy.outcome(for: choice, liveProviders: live.map(\.project.provider))
            if outcome == .stopThenTerminate {
                let sessions = sessions
                let stopping = live.filter { QuitPolicy.stops($0.project.provider, on: choice) }
                Task {
                    await sessions.stop(stopping)
                    onStopped()
                }
            }
            return outcome
        }
    }
}
