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

    func begin(_ deviceID: String, _ recording: ActiveRecording) {
        recordings[deviceID] = recording
    }

    func end(_ deviceID: String) throws -> ActiveRecording {
        guard let recording = recordings.removeValue(forKey: deviceID) else {
            throw DeviceActionError.notRecording
        }
        return recording
    }
}
