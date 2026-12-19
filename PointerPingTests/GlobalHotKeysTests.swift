import Carbon.HIToolbox
import XCTest

@MainActor
final class FakeHotKeyBackend: HotKeyBackend {
    enum Operation: Equatable {
        case register(KeyCombo), unregister(KeyCombo)
    }
    var receive: (@MainActor (UInt32, Bool) -> Void)?
    var active: [KeyCombo: UInt32] = [:]
    var unavailable: Set<KeyCombo> = []
    var removalFailure: UInt32?
    var failedRemovalsRemaining = 0
    var operations: [Operation] = []

    func install(_ receive: @escaping @MainActor (UInt32, Bool) -> Void) -> OSStatus {
        self.receive = receive
        return noErr
    }

    func register(_ combo: KeyCombo, id: UInt32) -> OSStatus {
        operations.append(.register(combo))
        guard !unavailable.contains(combo), active[combo] == nil else {
            return OSStatus(eventHotKeyExistsErr)
        }
        active[combo] = id
        return noErr
    }

    func unregister(_ id: UInt32) -> OSStatus {
        guard let combo = active.first(where: { $0.value == id })?.key else { return OSStatus(paramErr) }
        operations.append(.unregister(combo))
        if failedRemovalsRemaining > 0 {
            failedRemovalsRemaining -= 1
            return OSStatus(paramErr)
        }
        guard removalFailure != id else { return OSStatus(paramErr) }
        active[combo] = nil
        return noErr
    }

    func uninstallHandler() {
        receive = nil
    }
}

final class GlobalHotKeysTests: XCTestCase {
    private let first = KeyCombo(keyCode: UInt32(kVK_ANSI_1), modifiers: UInt32(controlKey | cmdKey))
    private let other = KeyCombo(keyCode: UInt32(kVK_ANSI_1), modifiers: UInt32(optionKey | cmdKey))

    func testDefaultShortcutsMatchPhysicalKeys() {
        let actions: [PointerAction] = [.jump(1), .jump(2), .jump(3), .locate, .goBack]
        XCTAssertEqual(PointerAction.defaults, actions)
        XCTAssertEqual(actions.compactMap { $0.defaultCombo?.label }, ["⌃⌘1", "⌃⌘2", "⌃⌘3", "⌃⌘C", "⌃⌘`"])
        let codes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_C, kVK_ANSI_Grave]
        XCTAssertEqual(actions.compactMap(\.defaultKeyCode), codes.map { UInt32($0) })
    }

    func testAdditionalDisplayDefaultsUseTheRemainingNumberRowKeys() throws {
        let codes = [kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (number, code) in zip(4...9, codes) {
            let combo = try XCTUnwrap(PointerAction.jump(number).defaultCombo)
            XCTAssertEqual(combo.keyCode, UInt32(code))
            XCTAssertEqual(combo.modifiers, UInt32(controlKey | cmdKey))
            XCTAssertEqual(combo.label, "⌃⌘\(number)")
            XCTAssertTrue(combo.isValid)
        }
        for number in [Int.min, -1, 0, 10, 11, Int.max] {
            XCTAssertNil(PointerAction.jump(number).defaultCombo)
        }
    }

    @MainActor
    func testPauseReportsFailedReleaseAndRetriesBeforeResume() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        _ = keys.start([.locate: first]) { _ in XCTFail("Unexpected key press") }
        let old = try XCTUnwrap(backend.active[first])
        backend.removalFailure = old
        XCTAssertFalse(keys.stop())
        XCTAssertNil(backend.receive)
        backend.removalFailure = nil
        let result = keys.start([.locate: first]) { _ in XCTFail("Stale key fired") }
        XCTAssertEqual(result[.locate], noErr)
        XCTAssertNotEqual(backend.active[first], old)
        backend.receive?(old, true)
        XCTAssertTrue(keys.stop())
        XCTAssertTrue(backend.active.isEmpty)
    }

    @MainActor
    func testReleaseRequiresAMatchingPressFromTheCurrentRegistration() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        var presses: [PointerAction] = []
        var releases: [PointerAction] = []
        _ = keys.start([.locate: first]) { presses.append($0) } onRelease: { releases.append($0) }
        defer { keys.stop() }
        let old = try XCTUnwrap(backend.active[first])
        backend.receive?(old, false)
        backend.receive?(old, true)
        backend.receive?(old, true)
        XCTAssertEqual(keys.replace(.locate, with: other), noErr)
        let current = try XCTUnwrap(backend.active[other])
        backend.receive?(current, true)
        backend.receive?(old, false)
        backend.receive?(current, true)
        XCTAssertTrue(releases.isEmpty)
        backend.receive?(current, false)
        backend.receive?(current, false)
        XCTAssertEqual(presses, [.locate, .locate])
        XCTAssertEqual(releases, [.locate])
        backend.receive?(current, true)
        keys.resetPressedKeys()
        backend.receive?(current, false)
        XCTAssertEqual(releases, [.locate])
    }

    @MainActor
    func testHoldingAKeyFiresOnceUntilRelease() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        var events: [PointerAction] = []
        _ = keys.start([.locate: first]) { events.append($0) }
        let id = try XCTUnwrap(backend.active[first])
        backend.receive?(id, true)
        backend.receive?(id, true)
        XCTAssertEqual(events, [.locate])
        backend.receive?(id, false)
        backend.receive?(id, true)
        XCTAssertEqual(events, [.locate, .locate])
    }

    @MainActor
    func testSameKeyWithDifferentModifiersHasIndependentPressState() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        var events: [PointerAction] = []
        _ = keys.start([.jump(1): first, .locate: other]) { events.append($0) }
        let a = try XCTUnwrap(backend.active[first])
        let b = try XCTUnwrap(backend.active[other])
        XCTAssertNotEqual(a, b)
        backend.receive?(a, true)
        backend.receive?(b, true)
        backend.receive?(b, false)
        backend.receive?(a, true)
        backend.receive?(b, true)
        XCTAssertEqual(events, [.jump(1), .locate, .locate])
    }

    @MainActor
    func testSleepResetAndStopRecoverFromMissingRelease() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        var events: [PointerAction] = []
        _ = keys.start([.goBack: first]) { events.append($0) }
        let old = try XCTUnwrap(backend.active[first])
        backend.receive?(old, true)
        keys.resetPressedKeys()
        backend.receive?(old, true)
        keys.stop()
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertNil(backend.receive)
        _ = keys.start([.goBack: first]) { events.append($0) }
        let current = try XCTUnwrap(backend.active[first])
        XCTAssertNotEqual(current, old)
        backend.receive?(old, true)
        XCTAssertEqual(events, [.goBack, .goBack])
        backend.receive?(current, true)
        XCTAssertEqual(events.count, 3)
    }

    @MainActor
    func testReplacementRegistersFirstAndRejectsStaleEvents() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        var events: [PointerAction] = []
        _ = keys.start([.jump(1): first]) { events.append($0) }
        let old = try XCTUnwrap(backend.active[first])
        backend.operations.removeAll()
        XCTAssertEqual(keys.replace(.jump(1), with: other), noErr)
        XCTAssertEqual(backend.operations, [.register(other), .unregister(first)])
        let new = try XCTUnwrap(backend.active[other])
        backend.receive?(old, true)
        XCTAssertTrue(events.isEmpty)
        backend.receive?(new, true)
        backend.receive?(old, false)
        backend.receive?(new, true)
        XCTAssertEqual(events, [.jump(1)])
        XCTAssertEqual(keys.replace(.jump(1), with: other), noErr)
        XCTAssertEqual(backend.active, [other: new])
    }

    @MainActor
    func testSystemRejectionAndUnregisterFailureKeepOriginalBinding() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        var events: [PointerAction] = []
        _ = keys.start([.locate: first]) { events.append($0) }
        let old = try XCTUnwrap(backend.active[first])
        backend.unavailable.insert(other)
        XCTAssertEqual(keys.replace(.locate, with: other), OSStatus(eventHotKeyExistsErr))
        XCTAssertEqual(backend.active, [first: old])
        backend.unavailable.remove(other)
        backend.removalFailure = old
        XCTAssertNotEqual(keys.replace(.locate, with: other), noErr)
        XCTAssertEqual(backend.active, [first: old])
        backend.receive?(old, true)
        XCTAssertEqual(events, [.locate])
    }

    @MainActor
    func testResumeIsolatesFailuresAndAllConflictsCanStillBeRepaired() async throws {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        let bindings: [PointerAction: KeyCombo] = [.jump(1): first, .locate: other]
        var events: [PointerAction] = []
        _ = keys.start(bindings) { events.append($0) }
        keys.stop()
        backend.unavailable.insert(other)
        let results = keys.start(bindings) { events.append($0) }
        XCTAssertEqual(results[.jump(1)], noErr)
        XCTAssertEqual(results[.locate], OSStatus(eventHotKeyExistsErr))
        let id = try XCTUnwrap(backend.active[first])
        backend.receive?(id, true)
        XCTAssertEqual(events, [.jump(1)])
        keys.stop()
        backend.unavailable.insert(first)
        _ = keys.start(bindings) { events.append($0) }
        XCTAssertTrue(backend.active.isEmpty)
        backend.unavailable.remove(other)
        XCTAssertEqual(keys.replace(.locate, with: other), noErr)
        let recovered = try XCTUnwrap(backend.active[other])
        backend.receive?(recovered, true)
        XCTAssertEqual(events, [.jump(1), .locate])
    }

    @MainActor
    func testProbeNeverLeavesARegistrationWhilePaused() async {
        let backend = FakeHotKeyBackend()
        let keys = GlobalHotKeys(backend: backend)
        XCTAssertEqual(keys.probe(first), noErr)
        XCTAssertEqual(backend.operations, [.register(first), .unregister(first)])
        backend.unavailable.insert(other)
        XCTAssertEqual(keys.probe(other), OSStatus(eventHotKeyExistsErr))
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertNil(backend.receive)
    }
}
