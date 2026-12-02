import Foundation
import Observation

@MainActor
@Observable
public final class SessionStore {
    public private(set) var sessions: [RunSession] = []
    @ObservationIgnored private var pendingStarts: [SessionKey: Task<RunSession, any Error>] = [:]
    @ObservationIgnored private let logDirectory: URL?
    @ObservationIgnored private let rotateAtBytes: Int
    @ObservationIgnored private let notificationSink: (any SessionNotificationSink)?

    public init(
        logDirectory: URL? = nil,
        rotateAtBytes: Int = SessionLogWriter.defaultRotationBytes,
        notificationSink: (any SessionNotificationSink)? = nil
    ) {
        self.logDirectory = logDirectory
        self.rotateAtBytes = rotateAtBytes
        self.notificationSink = notificationSink
    }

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

    @discardableResult
    public func reload(_ session: RunSession) async throws -> Duration {
        session.markReloading()
        do {
            return try await ReloadTrace.trace { try await session.handle.hotReload() }
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    @discardableResult
    public func restart(_ session: RunSession) async throws -> Duration {
        session.markReloading()
        do {
            return try await ReloadTrace.trace { try await session.handle.hotRestart() }
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    public func reloadAll(in project: Project) async {
        let targets = SessionGrouping.reloadableSessions(of: project, in: sessions)
        let tasks = targets.map { session in
            Task { _ = try? await self.reload(session) }
        }
        for task in tasks {
            await task.value
        }
    }

    public func stop(_ session: RunSession) async {
        session.markStopRequested()
        await session.handle.stop()
    }

    public func dismiss(_ session: RunSession) {
        sessions.removeAll { $0 === session }
        session.markStopRequested()
        let handle = session.handle
        Task { await handle.stop() }
    }

    private func replace(project: Project, target: Target, device: Device, provider: any Provider) async throws -> RunSession {
        if let existing = sessions.first(where: { $0.matches(project: project, target: target, device: device) }) {
            existing.markStopRequested()
            await existing.handle.stop()
            sessions.removeAll { $0 === existing }
        }
        let handle = try await provider.run(project: project, target: target, device: device)
        let id = UUID()
        let writer = logDirectory.map {
            SessionLogWriter(directory: $0, projectName: project.name, sessionID: id, rotateAtBytes: rotateAtBytes)
        }
        let session = RunSession(id: id, project: project, target: target, device: device, handle: handle, logFileURL: writer?.fileURL)
        sessions.append(session)
        pump(events: handle.events, into: session, writer: writer)
        return session
    }

    private func pump(events: AsyncStream<RunEvent>, into session: RunSession, writer: SessionLogWriter?) {
        let batcher = EventBatcher()
        let sink = notificationSink
        Task.detached(priority: .utility) {
            for await event in events {
                await batcher.add(event)
            }
            await batcher.finish()
        }
        Task.detached(priority: .utility) {
            for await batch in batcher.batches {
                let signpost = Signposts.begin(.logBatch)
                defer { Signposts.end(signpost) }
                await Self.deliver(batch, to: session, sink: sink)
                let lines = batch.compactMap(\.logLine)
                if let writer, !lines.isEmpty {
                    await writer.append(lines)
                }
            }
            await writer?.close()
        }
    }

    private nonisolated static func deliver(_ batch: [RunEvent], to session: RunSession, sink: (any SessionNotificationSink)?) async {
        await MainActor.run {
            let kinds = session.applyBatch(batch)
            if !kinds.isEmpty {
                sink?.notify(kinds, for: session)
            }
        }
    }
}

private struct SessionKey: Hashable {
    let project: Project
    let target: Target
    let device: Device
}
