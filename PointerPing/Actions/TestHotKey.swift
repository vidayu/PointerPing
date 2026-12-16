import Carbon.HIToolbox

@MainActor
final class TestHotKey {
    // One application-wide registration. The C callback never borrows a Swift pointer.
    private static var active: TestHotKey?
    private static let keyID = EventHotKeyID(signature: 0x5050494E, id: 3) // PPIN
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var isDown = false
    private var onPress: (@MainActor () -> Void)?

    func start(onPress: @escaping @MainActor () -> Void) -> OSStatus {
        guard Self.active == nil else { return OSStatus(eventHotKeyExistsErr) }

        let target = GetApplicationEventTarget()
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let install = InstallEventHandler(
            target, { _, event, _ in TestHotKey.handle(event) },
            events.count, events, nil, &handler
        )
        guard install == noErr else { return install }

        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_3), UInt32(controlKey | cmdKey), Self.keyID,
            target, UInt32(kEventHotKeyExclusive), &hotKey
        )
        guard status == noErr else {
            stop()
            return status
        }
        self.onPress = onPress
        Self.active = self
        return noErr
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        onPress = nil
        isDown = false
        if Self.active === self { Self.active = nil }
    }

    private nonisolated static func handle(_ event: EventRef?) -> OSStatus {
        guard let event else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        let kind = GetEventKind(event)
        // The application event target dispatches hotkeys on the main thread.
        return MainActor.assumeIsolated {
            guard status == noErr, id.signature == keyID.signature, id.id == keyID.id,
                  let active else { return OSStatus(eventNotHandledErr) }
            if kind == kEventHotKeyReleased {
                active.isDown = false
            } else if !active.isDown {
                active.isDown = true
                active.onPress?()
            }
            return noErr
        }
    }
}
