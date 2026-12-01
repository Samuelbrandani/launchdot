import Observation

@MainActor
@Observable
public final class SessionStore {
    public private(set) var sessions: [RunSession] = []

    public init() {}

    @discardableResult
    public func start(project: Project, target: Target, device: Device, provider: any Provider) async throws -> RunSession {
        if let existing = sessions.first(where: { $0.matches(project: project, target: target, device: device) }) {
            await existing.handle.stop()
            sessions.removeAll { $0 === existing }
        }
        let handle = try await provider.run(project: project, target: target, device: device)
        let session = RunSession(project: project, target: target, device: device, handle: handle)
        sessions.append(session)
        Task { [weak session] in
            for await event in handle.events {
                session?.apply(event)
            }
        }
        return session
    }

    public func reload(_ session: RunSession) async throws {
        session.markReloading()
        do {
            _ = try await session.handle.hotReload()
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    public func restart(_ session: RunSession) async throws {
        session.markReloading()
        do {
            _ = try await session.handle.hotRestart()
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    public func stop(_ session: RunSession) async {
        await session.handle.stop()
    }

    public func dismiss(_ session: RunSession) {
        sessions.removeAll { $0 === session }
    }
}
