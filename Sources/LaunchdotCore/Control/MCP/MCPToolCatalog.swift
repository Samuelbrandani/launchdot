import Foundation

private struct ArgumentSpec {
    let argument: MCPArgument
    let type: MCPSchemaType
    let description: String
    var isRequired = false
    var minimum: Int?
    var maximum: Int?

    static func text(_ argument: MCPArgument, _ description: String, required: Bool = false) -> ArgumentSpec {
        ArgumentSpec(argument: argument, type: .string, description: description, isRequired: required)
    }

    static func integer(_ argument: MCPArgument, _ description: String, minimum: Int, maximum: Int? = nil) -> ArgumentSpec {
        ArgumentSpec(argument: argument, type: .integer, description: description, minimum: minimum, maximum: maximum)
    }
}

enum MCPToolCatalog {
    static var definitions: [MCPToolDefinition] {
        ControlCommand.allCases.map(definition(for:))
    }

    static func definition(for tool: ControlCommand) -> MCPToolDefinition {
        let session = ArgumentSpec.text(.session, "Session id or unique id prefix. Defaults to the active session.")
        let device = ArgumentSpec.text(.device, "Device id or name. Defaults to the active session's device.")
        switch tool {
        case .listProjects:
            return make(tool, "List the projects Launchdot knows about, with their run targets.", [])
        case .listDevices:
            return make(tool, "List connected devices plus emulators and simulators that can be booted. State is booted, offline or available.", [])
        case .listSessions:
            return make(tool, "List running and recently finished run sessions with their status.", [])
        case .run:
            return make(tool, "Start a run session on a booted device. Omitted arguments use the project containing the working directory and the last used target and device.", [
                .text(.project, "Project name or path."),
                .text(.target, "Target name, for example dev."),
                .text(.device, "Device id or name. The device must be booted.")
            ])
        case .hotReload:
            return make(tool, "Hot reload a session. Returns the reload duration, or the error and recent log lines when it fails.", [session])
        case .hotRestart:
            return make(tool, "Hot restart a session. Returns the restart duration, or the error and recent log lines when it fails.", [session])
        case .stop:
            return make(tool, "Stop a session.", [session])
        case .readLog:
            return make(tool, "Read the tail of a session log. Returns the lines and a cursor; pass the cursor back as since to read only newer lines.", [
                session,
                .integer(.lines, "Number of lines to return, newest last.", minimum: 1, maximum: ControlLimits.maxLogLines),
                .integer(.since, "Cursor returned by a previous read_log call. Only newer lines are returned.", minimum: 0)
            ])
        case .screenshot:
            return make(tool, "Take a screenshot of a device. Returns the image and the saved file path.", [device])
        case .openDeepLink:
            return make(tool, "Open a deep link or URL on a device.", [
                .text(.url, "The URL to open, for example myapp://orders/42.", required: true),
                device
            ])
        case .bootDevice:
            return make(tool, "Boot an emulator or simulator.", [
                .text(.device, "Device id or name of an emulator or simulator.", required: true)
            ])
        }
    }

    private static func make(_ tool: ControlCommand, _ description: String, _ arguments: [ArgumentSpec]) -> MCPToolDefinition {
        let required = arguments.filter(\.isRequired).map(\.argument.rawValue)
        return MCPToolDefinition(
            name: tool.rawValue,
            description: description,
            inputSchema: MCPInputSchema(
                type: .object,
                properties: Dictionary(uniqueKeysWithValues: arguments.map {
                    (
                        $0.argument.rawValue,
                        MCPSchemaProperty(type: $0.type, description: $0.description, minimum: $0.minimum, maximum: $0.maximum)
                    )
                }),
                required: required.isEmpty ? nil : required,
                additionalProperties: false
            )
        )
    }
}

enum MCPToolMapping {
    static func request(for tool: ControlCommand, arguments: MCPToolArguments, workingDirectory: String) throws -> ControlRequest {
        switch tool {
        case .listProjects:
            return .listProjects
        case .listDevices:
            return .listDevices
        case .listSessions:
            return .listSessions
        case .run:
            var parameters = RunParameters(target: arguments.target, device: arguments.device, workingDirectory: workingDirectory)
            if let project = arguments.project {
                if let path = PathMatching.absolutePathIfPathLike(project, relativeTo: workingDirectory) {
                    parameters.workingDirectory = path
                } else {
                    parameters.project = project
                }
            }
            return .run(parameters)
        case .hotReload:
            return .hotReload(SessionParameters(session: arguments.session))
        case .hotRestart:
            return .hotRestart(SessionParameters(session: arguments.session))
        case .stop:
            return .stop(SessionParameters(session: arguments.session))
        case .readLog:
            return .readLog(ReadLogParameters(
                session: arguments.session,
                lines: arguments.lines.map { ControlLimits.clampedLogLines($0) },
                since: arguments.since
            ))
        case .screenshot:
            return .screenshot(DeviceParameters(device: arguments.device))
        case .openDeepLink:
            guard let url = arguments.url else { throw MCPToolCallError.missingArgument(.url) }
            return .openDeepLink(DeepLinkParameters(url: url, device: arguments.device))
        case .bootDevice:
            guard let device = arguments.device else { throw MCPToolCallError.missingArgument(.device) }
            return .bootDevice(BootParameters(device: device))
        }
    }
}
