import Foundation

public enum DeviceActionError: Error, Equatable, Sendable {
    case toolMissing(ExternalTool)
    case commandFailed(tool: ExternalTool, exitCode: Int32, message: String)
    case malformedOutput(String)
    case rejected(String)
    case unsupported(action: String, device: String)
    case invalidState(String)
    case alreadyRecording
    case notRecording
    case unsupportedArtifact(String)
    case emulatorExited(Int32)
    case invalidName(String)
}

extension DeviceActionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .toolMissing(let tool):
            "\(tool.rawValue) was not found. Open Diagnostics to see which tools are missing."
        case .commandFailed(let tool, let exitCode, let message):
            message.isEmpty ? "\(tool.rawValue) failed with exit code \(exitCode)." : "\(tool.rawValue) failed: \(message)"
        case .malformedOutput(let what):
            "Could not read the output of \(what)."
        case .rejected(let message):
            message
        case .unsupported(let action, let device):
            "\(device) does not support \(action)."
        case .invalidState(let message):
            message
        case .alreadyRecording:
            "This device is already being recorded."
        case .notRecording:
            "This device is not being recorded."
        case .unsupportedArtifact(let name):
            "\(name) cannot be installed on this device."
        case .emulatorExited(let code):
            "The emulator exited right after starting (code \(code))."
        case .invalidName(let name):
            "\"\(name)\" is not a valid name. Use letters, digits, dot, dash and underscore."
        }
    }
}
