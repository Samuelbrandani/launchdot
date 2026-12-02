import Observation

@MainActor
public final class SessionActivityObserver {
    private let sessions: SessionStore
    private let assertion: ActivityAssertion

    public init(sessions: SessionStore, assertion: ActivityAssertion) {
        self.sessions = sessions
        self.assertion = assertion
    }

    public func start() {
        evaluate()
    }

    private func evaluate() {
        let hasActiveSessions = withObservationTracking {
            ActivityPolicy.hasActiveSessions(sessions.sessions.map(\.status))
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.evaluate()
            }
        }
        assertion.update(hasActiveSessions: hasActiveSessions)
    }
}
