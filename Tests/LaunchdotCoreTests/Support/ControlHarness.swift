import Foundation
@testable import LaunchdotCore

enum ControlHarnessError: Error {
    case runFailed(ControlResponse)
}

@MainActor
struct ControlHarness {
    static let project = ControlFixtures.detected("demo", root: "/work/demo", targets: ["dev"])
    static let iPhone = ControlFixtures.device("sim-1", name: "iPhone 17")
    static let pixel = ControlFixtures.device("emu-1", name: "Pixel 8", platform: .android, kind: .emulator, state: .available)
    static let screenshotURL = URL(fileURLWithPath: "/tmp/shot.png")

    let handler: LiveControlHandler
    let store: SessionStore
    let activeID: LockedValue<UUID?>
    let performed: LockedValue<[DeviceAction]>
    let remembered: LockedValue<[String]>

    static func make(
        handles: [any RunHandle] = [],
        devices: [Device] = [iPhone, pixel],
        supportsActions: Bool = true,
        lastSelection: LastSelection? = nil
    ) -> ControlHarness {
        let store = SessionStore()
        let activeID = LockedValue<UUID?>(nil)
        let performed = LockedValue<[DeviceAction]>([])
        let remembered = LockedValue<[String]>([])
        let provider = FakeProvider(handles: handles)
        let known = project
        let sources = ControlSources(
            projects: { [known] },
            devices: { devices },
            provider: { _ in provider },
            lastSelection: { _ in lastSelection },
            rememberSelection: { project, target, device in
                remembered.mutate { $0.append("\(project.name)/\(target.name)/\(device.id)") }
            },
            activeSessionID: { activeID.value },
            supports: { _, _ in supportsActions },
            perform: { action, _ in
                performed.mutate { $0.append(action) }
                return action == .screenshot ? .file(screenshotURL) : .done
            }
        )
        return ControlHarness(
            handler: LiveControlHandler(sessions: store, sources: sources),
            store: store,
            activeID: activeID,
            performed: performed,
            remembered: remembered
        )
    }

    func run(cwd: String = "/work/demo") async throws -> SessionSummary {
        let response = await handler.handle(.run(RunParameters(workingDirectory: cwd)))
        guard case .session(let summary) = response else { throw ControlHarnessError.runFailed(response) }
        activeID.mutate { $0 = UUID(uuidString: summary.id) }
        return summary
    }
}
