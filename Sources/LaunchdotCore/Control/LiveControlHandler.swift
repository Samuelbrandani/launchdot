import Foundation

enum ControlErrorMessage {
    static func describe(_ error: Error) -> String {
        if let flutter = error as? FlutterRunError {
            switch flutter {
            case .notRunning: return "The session is not running."
            case .requestFailed(let message): return message
            case .processExited: return "The flutter process exited."
            }
        }
        return error.localizedDescription
    }
}

extension SessionSummary {
    @MainActor
    init(_ session: RunSession, isActive: Bool) {
        self.init(
            id: session.id.uuidString.lowercased(),
            project: session.project.name,
            target: session.target.name,
            deviceId: session.device.id,
            deviceName: session.device.name,
            state: SessionState(session.status),
            startedAtEpochSeconds: Int(session.startedAt.timeIntervalSince1970),
            webURL: session.webURL?.absoluteString,
            lastReloadMilliseconds: session.lastReload?.wholeMilliseconds,
            failureSummary: session.failureSummary,
            isActive: isActive
        )
    }
}

@MainActor
public final class LiveControlHandler: ControlHandler {
    private static let failureLogLines = 20

    private let sessions: SessionStore
    private let sources: ControlSources
    private var lastRunProject: Project?

    public init(sessions: SessionStore, sources: ControlSources) {
        self.sessions = sessions
        self.sources = sources
    }

    public func handle(_ request: ControlRequest) async -> ControlResponse {
        do {
            return try await respond(to: request)
        } catch let error as ControlError {
            return .failure(error)
        } catch {
            return .failure(ControlError(.actionFailed, ControlErrorMessage.describe(error)))
        }
    }

    private func respond(to request: ControlRequest) async throws -> ControlResponse {
        switch request {
        case .listProjects:
            return .projects(await sources.projects().map { ProjectSummary($0) })
        case .listDevices:
            return .devices(await sources.devices().map { DeviceSummary($0) })
        case .listSessions:
            let activeID = sources.activeSessionID()
            return .sessions(sessions.sessions.map { SessionSummary($0, isActive: $0.id == activeID) })
        case .run(let parameters):
            return try await run(parameters)
        case .hotReload(let parameters):
            return try await reload(parameters, kind: .reload)
        case .hotRestart(let parameters):
            return try await reload(parameters, kind: .restart)
        case .stop(let parameters):
            return try await stop(parameters)
        case .readLog(let parameters):
            return try readLog(parameters)
        case .screenshot(let parameters):
            return try await screenshot(parameters)
        case .openDeepLink(let parameters):
            return try await openDeepLink(parameters)
        case .bootDevice(let parameters):
            return try await boot(parameters)
        }
    }

    private var recentProjects: [Project] {
        [lastRunProject].compactMap { $0 } + sessions.sessions.reversed().map(\.project)
    }

    private func run(_ parameters: RunParameters) async throws -> ControlResponse {
        let detected = try ControlResolver.project(
            reference: parameters.project,
            workingDirectory: parameters.workingDirectory,
            entries: await sources.projects(),
            recent: recentProjects
        )
        let last = sources.lastSelection(detected.project)
        let target = try ControlResolver.target(reference: parameters.target, in: detected, last: last)
        let device = try await bootedDevice(reference: parameters.device, preferredID: last?.deviceId)
        guard let provider = try await sources.provider(detected.project) else {
            throw ControlError(.unsupported, "No provider is available for \(detected.project.provider.rawValue) projects.")
        }
        let session = try await sessions.start(project: detected.project, target: target, device: device, provider: provider)
        sources.rememberSelection(detected.project, target, device)
        lastRunProject = detected.project
        return .session(SessionSummary(session, isActive: session.id == sources.activeSessionID()))
    }

    private func reload(_ parameters: SessionParameters, kind: ReloadKind) async throws -> ControlResponse {
        let session = try resolveSession(parameters.session)
        do {
            let duration: Duration
            switch kind {
            case .reload: duration = try await sessions.reload(session)
            case .restart: duration = try await sessions.restart(session)
            }
            return .reloaded(ReloadSummary(
                sessionId: session.id.uuidString.lowercased(),
                kind: kind,
                durationMilliseconds: duration.wholeMilliseconds
            ))
        } catch {
            throw ControlError(
                .actionFailed,
                ControlErrorMessage.describe(error),
                details: Array(session.log.lines.suffix(Self.failureLogLines))
            )
        }
    }

    private func stop(_ parameters: SessionParameters) async throws -> ControlResponse {
        let session = try resolveSession(parameters.session)
        await sessions.stop(session)
        return .done(MessageSummary(message: "Stopped \(session.project.name) \(session.target.name) on \(session.device.name)."))
    }

    private func readLog(_ parameters: ReadLogParameters) throws -> ControlResponse {
        let session = try resolveSession(parameters.session)
        let window = session.log.window(after: parameters.since, limit: ControlLimits.clampedLogLines(parameters.lines))
        return .log(LogSummary(sessionId: session.id.uuidString.lowercased(), lines: window.lines, cursor: window.cursor))
    }

    private func screenshot(_ parameters: DeviceParameters) async throws -> ControlResponse {
        let device = try await actionDevice(parameters.device)
        try requireSupport(.screenshot, on: device, label: "screenshots")
        switch try await sources.perform(.screenshot, device) {
        case .file(let url):
            return .file(FileSummary(path: url.path))
        case .done:
            throw ControlError(.actionFailed, "The screenshot produced no file.")
        }
    }

    private func openDeepLink(_ parameters: DeepLinkParameters) async throws -> ControlResponse {
        guard let url = URL(string: parameters.url), url.scheme != nil else {
            throw ControlError(.invalidRequest, "\"\(parameters.url)\" is not a valid URL.")
        }
        let device = try await actionDevice(parameters.device)
        try requireSupport(.openDeepLink(url), on: device, label: "deep links")
        _ = try await sources.perform(.openDeepLink(url), device)
        return .done(MessageSummary(message: "Opened \(parameters.url) on \(device.name)."))
    }

    private func boot(_ parameters: BootParameters) async throws -> ControlResponse {
        guard ControlResolver.cleaned(parameters.device) != nil else {
            throw ControlError(.invalidRequest, "boot_device requires a device.")
        }
        let device = try ControlResolver.device(reference: parameters.device, among: await sources.devices())
        if device.state == .booted {
            return .done(MessageSummary(message: "\(device.name) is already booted."))
        }
        try requireSupport(.boot, on: device, label: "booting")
        _ = try await sources.perform(.boot, device)
        return .done(MessageSummary(message: "Booted \(device.name)."))
    }

    private func resolveSession(_ reference: String?) throws -> RunSession {
        let id = try ControlResolver.session(
            reference: reference,
            ids: sessions.sessions.map(\.id),
            activeID: sources.activeSessionID()
        )
        guard let session = sessions.sessions.first(where: { $0.id == id }) else {
            throw ControlError(.sessionNotFound, "The session no longer exists.")
        }
        return session
    }

    private func bootedDevice(reference: String?, preferredID: String? = nil) async throws -> Device {
        let all = await sources.devices()
        let booted = all.filter { $0.state == .booted }
        do {
            return try ControlResolver.device(reference: reference, among: booted, preferredID: preferredID)
        } catch let error as ControlError where error.code == .deviceNotFound {
            if let reference, let match = try? ControlResolver.device(reference: reference, among: all), match.state != .booted {
                throw ControlError(.deviceNotFound, "\(match.name) is not booted. Boot it first.")
            }
            throw error
        }
    }

    private func actionDevice(_ reference: String?) async throws -> Device {
        if ControlResolver.cleaned(reference) == nil, let session = try? resolveSession(nil) {
            return session.device
        }
        return try await bootedDevice(reference: reference)
    }

    private func requireSupport(_ action: DeviceAction, on device: Device, label: String) throws {
        guard sources.supports(action, device) else {
            throw ControlError(.unsupported, "\(device.name) does not support \(label).")
        }
    }
}
