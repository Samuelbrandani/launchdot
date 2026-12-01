import Foundation

public actor FlutterDaemon {
    private enum ProcessOutput: Sendable {
        case data(Data)
        case exit(Int32)
    }

    private struct PendingRequest {
        let method: DaemonMethod
        let continuation: CheckedContinuation<String, Error>
    }

    private static let launcher = URL(fileURLWithPath: "/usr/bin/env")
    private static let daemonArgument = "daemon"
    private static let shutdownGrace: Duration = .seconds(2)

    public nonisolated let id = UUID()
    public nonisolated let devices: AsyncStream<[Device]>
    private let devicesContinuation: AsyncStream<[Device]>.Continuation
    private let sdk: FlutterSDK
    private let environment: [String: String]
    private let startTimeout: Duration
    private let onUnexpectedExit: (@Sendable (UUID) async -> Void)?
    private var isStopping = false
    private var process: ChildProcess?
    private var generation = 0
    private var splitter = LineSplitter()
    private var connected = false
    private var connectWaiters: [CheckedContinuation<Void, Error>] = []
    private var startTimeoutTask: Task<Void, Never>?
    private var pending: [Int: PendingRequest] = [:]
    private var nextRequestId = 1
    private var knownDevices: [String: Device] = [:]
    public private(set) var isRunning = false
    public private(set) var isDiscoveryEnabled = false
    private var discoveryActive = false

    public init(
        sdk: FlutterSDK,
        environment: [String: String],
        startTimeout: Duration = .seconds(60),
        onUnexpectedExit: (@Sendable (UUID) async -> Void)? = nil
    ) {
        self.sdk = sdk
        self.environment = environment
        self.startTimeout = startTimeout
        self.onUnexpectedExit = onUnexpectedExit
        let (stream, continuation) = AsyncStream.makeStream(of: [Device].self, bufferingPolicy: .unbounded)
        devices = stream
        devicesContinuation = continuation
    }

    public func start() async throws {
        if isRunning {
            try await waitForConnection()
            if isDiscoveryEnabled && !discoveryActive {
                try await enableAndSeed()
            }
            return
        }
        try spawn()
        try await waitForConnection()
        if isDiscoveryEnabled {
            try await enableAndSeed()
        }
    }

    public func stop() async {
        guard isRunning, let child = process else { return }
        let stoppingGeneration = generation
        isStopping = true
        if connected, let line = try? DaemonRequest(method: .daemonShutdown, params: nil, id: takeRequestId()).encodedLine() {
            try? child.write(line)
        }
        await child.terminate(grace: Self.shutdownGrace)
        guard generation == stoppingGeneration else { return }
        finishProcess()
    }

    public func close() async {
        await stop()
        devicesContinuation.finish()
    }

    public func enableDiscovery() async throws {
        isDiscoveryEnabled = true
        try await enableAndSeed()
    }

    public func disableDiscovery() async throws {
        isDiscoveryEnabled = false
        discoveryActive = false
        guard isRunning, connected else { return }
        _ = try await call(.deviceDisable)
    }

    public func emulators() async throws -> [Emulator] {
        let line = try await call(.emulatorGetEmulators)
        return try DaemonParser.decodeResult([DaemonEmulatorPayload].self, from: line).map(\.emulator)
    }

    public func launchEmulator(id: String, coldBoot: Bool) async throws {
        _ = try await call(.emulatorLaunch, params: DaemonRequestParams(emulatorId: id, coldBoot: coldBoot))
    }

    private func spawn() throws {
        generation += 1
        isStopping = false
        let current = generation
        let child = ChildProcess(
            executable: Self.launcher,
            arguments: sdk.invocation + [Self.daemonArgument],
            workingDirectory: sdk.workingDirectory,
            environment: environment
        )
        let (output, outputContinuation) = AsyncStream.makeStream(of: ProcessOutput.self, bufferingPolicy: .unbounded)
        try child.start(
            onOutput: { data in outputContinuation.yield(.data(data)) },
            onExit: { status in
                outputContinuation.yield(.exit(status))
                outputContinuation.finish()
            }
        )
        process = child
        isRunning = true
        connected = false
        splitter = LineSplitter()
        knownDevices = [:]
        Task {
            for await chunk in output {
                consume(chunk, generation: current)
            }
        }
        startTimeoutTask = Task {
            try? await Task.sleep(for: startTimeout)
            guard !Task.isCancelled else { return }
            await expireStart(generation: current)
        }
    }

    private func consume(_ output: ProcessOutput, generation outputGeneration: Int) {
        guard outputGeneration == generation, isRunning else { return }
        switch output {
        case .data(let data):
            splitter.append(data).forEach(handle(line:))
        case .exit:
            splitter.flush().forEach(handle(line:))
            finishProcess(unexpected: !isStopping)
        }
    }

    private func handle(line: String) {
        guard let message = DaemonParser.parse(line) else { return }
        switch message {
        case .connected:
            markConnected()
        case .deviceAdded(let payload):
            knownDevices[payload.id] = payload.device
            publishDevices()
        case .deviceRemoved(let id):
            knownDevices.removeValue(forKey: id)
            publishDevices()
        case .response(let id, let error):
            resolve(id: id, error: error, line: line)
        case .logMessage, .other:
            break
        }
    }

    private func resolve(id: Int, error: String?, line: String) {
        guard let request = pending.removeValue(forKey: id) else { return }
        if let error {
            request.continuation.resume(throwing: FlutterDaemonError.requestFailed(error))
            return
        }
        if request.method == .deviceGetDevices,
           let payloads = try? DaemonParser.decodeResult([DaemonDevicePayload].self, from: line) {
            replaceKnownDevices(with: payloads)
        }
        request.continuation.resume(returning: line)
    }

    private func replaceKnownDevices(with payloads: [DaemonDevicePayload]) {
        knownDevices = Dictionary(payloads.map { ($0.id, $0.device) }, uniquingKeysWith: { _, latest in latest })
        publishDevices()
    }

    private func publishDevices() {
        devicesContinuation.yield(DeviceSorting.sorted(Array(knownDevices.values)))
    }

    private func markConnected() {
        connected = true
        startTimeoutTask?.cancel()
        startTimeoutTask = nil
        let waiters = connectWaiters
        connectWaiters = []
        waiters.forEach { $0.resume() }
    }

    private func expireStart(generation expired: Int) async {
        guard expired == generation, isRunning, !connected else { return }
        let child = process
        let waiters = connectWaiters
        connectWaiters = []
        finishProcess()
        waiters.forEach { $0.resume(throwing: FlutterDaemonError.startTimedOut) }
        await child?.terminate(grace: .zero)
    }

    private func finishProcess(unexpected: Bool = false) {
        guard isRunning else { return }
        isRunning = false
        connected = false
        discoveryActive = false
        isStopping = false
        process = nil
        startTimeoutTask?.cancel()
        startTimeoutTask = nil
        let waiters = connectWaiters
        connectWaiters = []
        waiters.forEach { $0.resume(throwing: FlutterDaemonError.processExited) }
        let requests = Array(pending.values)
        pending.removeAll()
        requests.forEach { $0.continuation.resume(throwing: FlutterDaemonError.processExited) }
        if unexpected, let handler = onUnexpectedExit {
            let daemonID = id
            Task {
                await handler(daemonID)
            }
        }
    }

    private func waitForConnection() async throws {
        if connected { return }
        guard isRunning else { throw FlutterDaemonError.processExited }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connectWaiters.append(continuation)
        }
    }

    private func enableAndSeed() async throws {
        _ = try await call(.deviceEnable)
        _ = try await call(.deviceGetDevices)
        discoveryActive = true
    }

    private func call(_ method: DaemonMethod, params: DaemonRequestParams? = nil) async throws -> String {
        guard isRunning, connected, let child = process else { throw FlutterDaemonError.notRunning }
        let request = DaemonRequest(method: method, params: params, id: takeRequestId())
        let line = try request.encodedLine()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            pending[request.id] = PendingRequest(method: method, continuation: continuation)
            do {
                try child.write(line)
            } catch {
                pending.removeValue(forKey: request.id)
                continuation.resume(throwing: error)
            }
        }
    }

    private func takeRequestId() -> Int {
        defer { nextRequestId += 1 }
        return nextRequestId
    }
}
