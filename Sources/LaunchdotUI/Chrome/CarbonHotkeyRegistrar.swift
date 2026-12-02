import Carbon.HIToolbox
import LaunchdotCore

@MainActor
final class CarbonHotkeyRegistrar: HotkeyRegistrar {
    private static let signature = OSType(0x4C44_4F54)

    private var references: [UInt32: EventHotKeyRef] = [:]
    private var handlerReference: EventHandlerRef?
    var onPressed: ((UInt32) -> Void)?

    init() {
        installHandler()
    }

    func register(id: UInt32, shortcut: Shortcut) -> Int32 {
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            OptionBits(0),
            &reference
        )
        if status == noErr, let reference {
            references[id] = reference
        }
        return status
    }

    func unregister(id: UInt32) {
        guard let reference = references.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(reference)
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let pressedID = hotKeyID.id
                MainActor.assumeIsolated {
                    let registrar = Unmanaged<CarbonHotkeyRegistrar>.fromOpaque(userData).takeUnretainedValue()
                    registrar.onPressed?(pressedID)
                }
                return OSStatus(noErr)
            },
            1,
            &eventType,
            userData,
            &handlerReference
        )
    }
}
