import Carbon.HIToolbox

@MainActor
protocol HotKeyBackend: AnyObject {
    func install(_ receive: @escaping @MainActor (UInt32, Bool) -> Void) -> OSStatus
    func register(_ combo: KeyCombo, id: UInt32) -> OSStatus
    func unregister(_ id: UInt32) -> OSStatus
    func uninstallHandler()
}

@MainActor
final class GlobalHotKeys {
    // Queued events from a retired binding must never match its replacement.
    private static var nextID: UInt32 = 0
    private let backend: any HotKeyBackend
    private typealias Binding = (id: UInt32, combo: KeyCombo)
    private var registered: [PointerAction: Binding] = [:]
    private var pendingRemovals: Set<UInt32> = []
    private var pressed: Set<PointerAction> = []
    private var onPress: (@MainActor (PointerAction) -> Void)?
    private var onRelease: (@MainActor (PointerAction) -> Void)?

    init(backend: any HotKeyBackend = CarbonHotKeyBackend()) {
        self.backend = backend
    }

    func start(
        _ bindings: [PointerAction: KeyCombo],
        onPress: @escaping @MainActor (PointerAction) -> Void,
        onRelease: (@MainActor (PointerAction) -> Void)? = nil
    ) -> [PointerAction: OSStatus] {
        guard self.onPress == nil else {
            return bindings.mapValues { _ in OSStatus(eventHotKeyExistsErr) }
        }
        let status = backend.install { [weak self] id, isDown in
            self?.receive(id, isDown: isDown)
        }
        guard status == noErr else { return bindings.mapValues { _ in status } }

        // Keep the handler even if every initial combination is unavailable.
        self.onPress = onPress
        self.onRelease = onRelease
        var results: [PointerAction: OSStatus] = [:]
        for (action, combo) in bindings {
            results[action] = replace(action, with: combo)
        }
        return results
    }

    func replace(_ action: PointerAction, with combo: KeyCombo) -> OSStatus {
        guard onPress != nil else { return OSStatus(eventNotHandledErr) }
        retryRemovals()
        let previous = registered[action]
        if previous?.combo == combo { return noErr }

        let id = Self.newID()
        let status = backend.register(combo, id: id)
        guard status == noErr else { return status }

        if let previous {
            let removal = backend.unregister(previous.id)
            guard removal == noErr else {
                _ = retire(id)
                return removal
            }
        }
        registered[action] = (id, combo)
        pressed.remove(action)
        return noErr
    }

    struct BatchFailure: Error {
        let combo: KeyCombo
        var rollbackFailures: [PointerAction: OSStatus] = [:]
    }

    // Reserve new keys before releasing any old ones. For swaps, wait until both
    // keys are free and give each a fresh ID so queued events cannot change actions.
    func replaceBatch(_ changes: [(action: PointerAction, combo: KeyCombo?)]) throws(BatchFailure) {
        retryRemovals()
        let original = registered
        let held = Set(original.values.map(\.combo))
        var staged: [PointerAction: Binding] = [:]

        func reserve(previouslyHeld: Bool) throws(BatchFailure) {
            for (action, combo) in changes {
                guard let combo, held.contains(combo) == previouslyHeld else { continue }
                let id = Self.newID()
                guard onPress != nil, backend.register(combo, id: id) == noErr else {
                    throw BatchFailure(combo: combo)
                }
                staged[action] = (id, combo)
            }
        }

        do throws(BatchFailure) {
            try reserve(previouslyHeld: false)
            for (action, _) in changes {
                if let old = original[action], !remove(action, keepOnFailure: true) {
                    throw BatchFailure(combo: old.combo)
                }
            }
            try reserve(previouslyHeld: true)
            for (action, binding) in staged { registered[action] = binding }
        } catch var failure {
            for binding in staged.values { _ = retire(binding.id) }
            for (action, old) in original where registered[action] == nil {
                let status = replace(action, with: old.combo)
                if status != noErr { failure.rollbackFailures[action] = status }
            }
            throw failure
        }
    }

    // A user-initiated removal can be cancelled if Carbon refuses to release
    // the key. Already retired actions instead ignore callbacks and retry later.
    @discardableResult
    func remove(_ action: PointerAction, keepOnFailure: Bool = false) -> Bool {
        guard let binding = registered[action] else { return true }
        let status = keepOnFailure ? backend.unregister(binding.id) : retire(binding.id)
        guard status == noErr || !keepOnFailure else { return false }
        registered[action] = nil
        pressed.remove(action)
        return status == noErr
    }

    var hasPendingRemovals: Bool { !pendingRemovals.isEmpty }

    // While paused, validate a combination without leaving a global binding behind.
    func probe(_ combo: KeyCombo) -> OSStatus {
        retryRemovals()
        let id = Self.newID()
        let status = backend.register(combo, id: id)
        guard status == noErr else { return status }
        let removal = retire(id)
        if removal != noErr { retryRemovals() }
        return pendingRemovals.contains(id) ? removal : noErr
    }

    // Keep failed handles for another attempt. Their events no longer map to actions.
    private func retire(_ id: UInt32) -> OSStatus {
        let status = backend.unregister(id)
        if status != noErr { pendingRemovals.insert(id) }
        return status
    }

    private func retryRemovals() {
        pendingRemovals = pendingRemovals.filter { backend.unregister($0) != noErr }
    }

    @discardableResult
    func stop() -> Bool {
        onPress = nil
        onRelease = nil
        for binding in registered.values { _ = retire(binding.id) }
        registered.removeAll()
        resetPressedKeys()
        retryRemovals()
        backend.uninstallHandler()
        return pendingRemovals.isEmpty
    }

    func resetPressedKeys() {
        pressed.removeAll()
    }

    private static func newID() -> UInt32 {
        nextID &+= 1
        return nextID
    }

    private func receive(_ id: UInt32, isDown: Bool) {
        guard let action = registered.first(where: { $0.value.id == id })?.key else { return }
        if !isDown {
            if pressed.remove(action) != nil { onRelease?(action) }
        } else if pressed.insert(action).inserted {
            onPress?(action)
        }
    }
}

@MainActor
private final class CarbonHotKeyBackend: HotKeyBackend {
    // One application-wide handler. The C callback never borrows a Swift pointer.
    private static let signature: OSType = 0x5050494E // PPIN
    private static var receive: (@MainActor (UInt32, Bool) -> Void)?
    private var handler: EventHandlerRef?
    private var refs: [UInt32: EventHotKeyRef] = [:]

    func install(_ receive: @escaping @MainActor (UInt32, Bool) -> Void) -> OSStatus {
        guard Self.receive == nil else { return OSStatus(eventHotKeyExistsErr) }
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(), { _, event, _ in CarbonHotKeyBackend.handle(event) },
            events.count, events, nil, &handler
        )
        if status == noErr { Self.receive = receive }
        return status
    }

    func register(_ combo: KeyCombo, id: UInt32) -> OSStatus {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref
        )
        guard status == noErr else { return status }
        guard let ref else { return OSStatus(paramErr) }
        refs[id] = ref
        return noErr
    }

    func unregister(_ id: UInt32) -> OSStatus {
        guard let ref = refs[id] else { return OSStatus(paramErr) }
        let status = UnregisterEventHotKey(ref)
        if status == noErr { refs[id] = nil }
        return status
    }

    func uninstallHandler() {
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
            Self.receive = nil
        }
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
            guard status == noErr, id.signature == signature, let receive else {
                return OSStatus(eventNotHandledErr)
            }
            receive(id.id, kind == kEventHotKeyPressed)
            return noErr
        }
    }
}
