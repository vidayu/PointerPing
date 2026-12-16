import Carbon.HIToolbox

extension PointerAction {
    var shortcut: String {
        switch self {
        case .jump(let number): "⌃⌘\(number)"
        case .locate: "⌃⌘0"
        case .goBack: "⌃⌘`"
        }
    }

    var defaultKeyCode: UInt32? {
        switch self {
        case .jump(1): UInt32(kVK_ANSI_1)
        case .jump(2): UInt32(kVK_ANSI_2)
        case .jump(3): UInt32(kVK_ANSI_3)
        case .jump: nil
        case .locate: UInt32(kVK_ANSI_0)
        case .goBack: UInt32(kVK_ANSI_Grave)
        }
    }
}

@MainActor
final class GlobalHotKeys {
    // One application-wide handler. The C callback never borrows a Swift pointer.
    private static var active: GlobalHotKeys?
    private static let signature: OSType = 0x5050494E // PPIN
    private var handler: EventHandlerRef?
    private var registered: [UInt32: (action: PointerAction, ref: EventHotKeyRef)] = [:]
    private var pressed: Set<PointerAction> = []
    private var onPress: (@MainActor (PointerAction) -> Void)?

    func start(onPress: @escaping @MainActor (PointerAction) -> Void) -> [PointerAction: OSStatus] {
        func failure(_ status: OSStatus) -> [PointerAction: OSStatus] {
            Dictionary(uniqueKeysWithValues: PointerAction.defaults.map { ($0, status) })
        }
        guard Self.active == nil else { return failure(OSStatus(eventHotKeyExistsErr)) }

        let target = GetApplicationEventTarget()
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let install = InstallEventHandler(
            target, { _, event, _ in GlobalHotKeys.handle(event) },
            events.count, events, nil, &handler
        )
        guard install == noErr else { return failure(install) }

        // A conflict affects only the shortcut that failed to register.
        var results: [PointerAction: OSStatus] = [:]
        for action in PointerAction.defaults {
            guard let code = action.defaultKeyCode else {
                results[action] = OSStatus(paramErr)
                continue
            }
            let id = EventHotKeyID(signature: Self.signature, id: code)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                code, UInt32(controlKey | cmdKey), id, target, UInt32(kEventHotKeyExclusive), &ref
            )
            results[action] = status
            if status == noErr, let ref {
                registered[id.id] = (action, ref)
            }
        }
        if registered.isEmpty {
            stop()
        } else {
            self.onPress = onPress
            Self.active = self
        }
        return results
    }

    func stop() {
        for key in registered.values { UnregisterEventHotKey(key.ref) }
        registered.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        onPress = nil
        resetPressedKeys()
        if Self.active === self { Self.active = nil }
    }

    func resetPressedKeys() {
        pressed.removeAll()
    }

    // Carbon may send multiple presses before the matching release.
    func shouldTrigger(_ action: PointerAction, isDown: Bool) -> Bool {
        if isDown { return pressed.insert(action).inserted }
        pressed.remove(action)
        return false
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
            guard status == noErr, id.signature == signature, let active,
                  let key = active.registered[id.id] else { return OSStatus(eventNotHandledErr) }
            if active.shouldTrigger(key.action, isDown: kind == kEventHotKeyPressed) {
                active.onPress?(key.action)
            }
            return noErr
        }
    }
}
