import Foundation

struct ActiveRecording: Sendable {
    let command: any RunningCommand
    let localFile: URL
    let remoteFile: String?
}

public actor RecordingRegistry {
    private var recordings: [String: ActiveRecording] = [:]

    public init() {}

    public func isRecording(_ deviceID: String) -> Bool {
        recordings[deviceID] != nil
    }

    func begin(_ deviceID: String, start: @Sendable () throws -> ActiveRecording) throws {
        guard recordings[deviceID] == nil else { throw DeviceActionError.alreadyRecording }
        recordings[deviceID] = try start()
    }

    func end(_ deviceID: String) throws -> ActiveRecording {
        guard let recording = endIfActive(deviceID) else {
            throw DeviceActionError.notRecording
        }
        return recording
    }

    func endIfActive(_ deviceID: String) -> ActiveRecording? {
        recordings.removeValue(forKey: deviceID)
    }
}
