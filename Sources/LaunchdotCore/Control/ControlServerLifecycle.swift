import Darwin
import Dispatch
import Foundation

@MainActor
public final class ControlServerLifecycle {
    private let socketURL: URL
    private let makeHandler: @MainActor () -> any ControlHandler
    private let onStartFailure: @Sendable (any Error) -> Void
    private var server: ControlServer?
    private var startTask: Task<Void, Never>?

    public init(
        socketURL: URL,
        makeHandler: @escaping @MainActor () -> any ControlHandler,
        onStartFailure: @escaping @Sendable (any Error) -> Void
    ) {
        self.socketURL = socketURL
        self.makeHandler = makeHandler
        self.onStartFailure = onStartFailure
    }

    public var isActive: Bool { server != nil }

    public func start() {
        guard server == nil else { return }
        let server = ControlServer(socketURL: socketURL, handler: makeHandler())
        self.server = server
        let onStartFailure = onStartFailure
        startTask = Task.detached {
            guard !Task.isCancelled else { return }
            do {
                try await server.start()
            } catch {
                onStartFailure(error)
            }
        }
    }

    @discardableResult
    public func stop() -> Task<Void, Never>? {
        guard let server else { return nil }
        self.server = nil
        let pending = startTask
        startTask = nil
        pending?.cancel()
        Darwin.unlink(socketURL.path)
        return Task.detached {
            await pending?.value
            await server.stop()
        }
    }

    public func stopAndWait(timeout: DispatchTimeInterval) {
        guard let stopping = stop() else { return }
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            await stopping.value
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeout)
    }
}
