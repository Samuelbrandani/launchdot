import Foundation

public struct DeviceActionRunner: Sendable {
    static let recordingStopTimeout: Duration = .seconds(10)

    let simctl: SimctlClient
    let adb: AdbClient
    let avd: AvdManagerClient
    let outputDirectory: URL
    let recordings: RecordingRegistry
    let namer: OutputFileNamer
    let now: @Sendable () -> Date
    let bundletool: BundletoolClient
    let devicectl: DevicectlClient
    let inspector: AppInspector

    public init(
        simctl: SimctlClient,
        adb: AdbClient,
        avd: AvdManagerClient,
        outputDirectory: URL,
        recordings: RecordingRegistry = RecordingRegistry(),
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: TimeZone = .current
    ) {
        self.simctl = simctl
        self.adb = adb
        self.avd = avd
        self.outputDirectory = outputDirectory
        self.recordings = recordings
        self.now = now
        namer = OutputFileNamer(timeZone: timeZone)
        bundletool = BundletoolClient(invoker: adb.invoker)
        devicectl = DevicectlClient(invoker: adb.invoker)
        inspector = AppInspector(invoker: adb.invoker)
    }

    public func supports(_ action: DeviceAction, on device: Device) -> Bool {
        DeviceActionSupport.supports(action, on: device)
    }

    public func perform(_ action: DeviceAction, on device: Device) async throws -> DeviceActionResult {
        guard supports(action, on: device) else { throw unsupported(action, device) }
        switch DeviceCategory(device) {
        case .simulator:
            return try await performOnSimulator(action, device)
        case .emulator, .physicalAndroid:
            return try await performOnAndroid(action, device)
        case .physicalIOS:
            return try await performOnPhysicalIOS(action, device)
        case .unsupported:
            throw unsupported(action, device)
        }
    }

    func unsupported(_ action: DeviceAction, _ device: Device) -> DeviceActionError {
        .unsupported(action: String(describing: action), device: device.name)
    }

    func outputFile(_ kind: OutputKind, for device: Device) throws -> URL {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        return namer.fileURL(in: outputDirectory, kind: kind, deviceName: device.name, date: now())
    }

    func beginRecording(on device: Device, start: (URL) throws -> ActiveRecording) async throws {
        guard await !recordings.isRecording(device.id) else { throw DeviceActionError.alreadyRecording }
        let file = try outputFile(.recording, for: device)
        let recording = try start(file)
        await recordings.begin(device.id, recording)
    }

    func finishRecording(on device: Device) async throws -> URL {
        let recording = try await recordings.end(device.id)
        if let remoteFile = recording.remoteFile {
            try await adb.stopScreenRecording(serial: device.id)
            await waitForRecordingToEnd(recording.command)
            try await adb.pull(serial: device.id, remotePath: remoteFile, to: recording.localFile)
            try? await adb.remove(serial: device.id, remotePath: remoteFile)
        } else {
            recording.command.interrupt()
            await waitForRecordingToEnd(recording.command)
        }
        return recording.localFile
    }

    private func waitForRecordingToEnd(_ command: any RunningCommand) async {
        if await command.exitCode(within: Self.recordingStopTimeout) == nil {
            command.terminate()
        }
    }
}
