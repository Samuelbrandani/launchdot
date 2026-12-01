import Observation

@MainActor
@Observable
public final class SessionStore {
    public private(set) var sessions: [RunSession] = []
    @ObservationIgnored private var pendingStarts: [SessionKey: Task<RunSession, any Error>] = [:]

    public init() {}

    @discardableResult
    public func start(project: Project, target: Target, device: Device, provider: any Provider) async throws -> RunSession {
        let key = SessionKey(project: project, target: target, device: device)
        let previous = pendingStarts[key]
        let task = Task { @MainActor in
            _ = try? await previous?.value
            return try await self.replace(project: project, target: target, device: device, provider: provider)
        }
        pendingStarts[key] = task
        defer {
            if pendingStarts[key] == task {
                pendingStarts[key] = nil
            }
        }
        return try await task.value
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
        guard !session.status.isTerminal else { return }
        let handle = session.handle
        Task { await handle.stop() }
    }

    private func replace(project: Project, target: Target, device: Device, provider: any Provider) async throws -> RunSession {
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
}

private struct SessionKey: Hashable {
    let project: Project
    let target: Target
    let device: Device
}
