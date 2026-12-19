import AppKit
import Carbon.HIToolbox
import SwiftUI
import CoreGraphics
import Foundation
import XCTest

final class PointerModelTests: XCTestCase {
    private let suite = "PointerPingTests.\(UUID().uuidString)"
    private let custom = KeyCombo(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(optionKey | cmdKey))

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @MainActor
    private func makeModel(_ backend: FakeHotKeyBackend) throws -> PointerModel {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return PointerModel(defaults: defaults, hotKeys: GlobalHotKeys(backend: backend))
    }

    @MainActor
    func testOnlyLocateHotKeyRequestsDirectionsIncludingAfterRebinding() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var requests: [Bool] = []
        model.start { action, source in requests.append(source.showsDirections(for: action)) }
        defer { model.stop() }
        for action in PointerAction.defaults {
            let combo = try XCTUnwrap(model.preferences.shortcuts[action])
            let id = try XCTUnwrap(backend.active[combo])
            backend.receive?(id, true)
            backend.receive?(id, true)
            backend.receive?(id, false)
            model.trigger(action)
        }
        XCTAssertEqual(requests, PointerAction.defaults.flatMap { [$0 == .locate, false] })

        requests.removeAll()
        model.highlights.automatic = false
        model.record(.locate)
        model.capture(custom)
        let id = try XCTUnwrap(backend.active[custom])
        backend.receive?(id, true)
        backend.receive?(id, false)
        model.togglePause()
        backend.receive?(id, true)
        model.trigger(.locate)
        XCTAssertEqual(requests, [true, false])
    }

    @MainActor
    func testMenuCommandsAreNeverTakenOverByGlobalShortcuts() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        model.start { _, _ in }
        let original = backend.active
        for code in [kVK_ANSI_Q, kVK_ANSI_Comma] {
            model.record(.locate)
            model.captureKey(UInt16(code), flags: .command)
            XCTAssertTrue(model.shortcutError?.contains("菜单") == true)
            XCTAssertEqual(backend.active, original)
            XCTAssertEqual(model.preferences, Preferences())
        }
    }

    @MainActor
    func testRecordingInterceptsRegisteredKeysAndEscapePreservesBinding() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        let original = model.preferences
        let locate = try XCTUnwrap(original.shortcuts[.locate])
        let id = try XCTUnwrap(backend.active[locate])
        model.record(.jump(1))
        backend.receive?(id, true)
        backend.receive?(id, false)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertNotNil(model.shortcutError)
        XCTAssertNil(model.recording)
        model.record(.jump(1))
        model.cancelRecording()
        model.capture(custom)
        XCTAssertNil(model.recording)
        XCTAssertNil(model.shortcutError)
        XCTAssertEqual(model.preferences, original)
        backend.receive?(id, true)
        XCTAssertEqual(actions, [.locate])
    }

    @MainActor
    func testSuccessfulChangeAndHighlightsSurviveRejectionAndRestart() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        let old = try XCTUnwrap(model.preferences.shortcuts[.goBack])
        model.record(.goBack)
        model.capture(custom)
        XCTAssertNil(backend.active[old])
        XCTAssertEqual(model.shortcut(for: .goBack), custom.label)
        let highlights = HighlightPreferences(automatic: false, color: .purple, duration: 1.2, style: .corners)
        model.highlights = highlights

        backend.unavailable.insert(old)
        model.record(.goBack)
        model.capture(old)
        XCTAssertNotNil(model.shortcutError)
        XCTAssertEqual(model.preferences.shortcuts[.goBack], custom)
        let id = try XCTUnwrap(backend.active[custom])
        backend.receive?(id, true)
        XCTAssertEqual(actions, [.goBack])
        model.stop()

        let restarted = try makeModel(backend)
        restarted.start { _, _ in }
        XCTAssertEqual(restarted.preferences.shortcuts[.goBack], custom)
        XCTAssertEqual(restarted.highlights, highlights)
        XCTAssertNil(restarted.storageError)
        XCTAssertNotNil(backend.active[custom])
        XCTAssertNil(backend.active[old])
    }

    @MainActor
    func testPausedEditProbesOnlyAndResumeIsolatesNewConflict() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        model.record(.jump(3))
        model.togglePause()
        XCTAssertTrue(model.isPaused)
        XCTAssertNil(model.recording)
        XCTAssertTrue(backend.active.isEmpty)
        backend.operations.removeAll()
        model.record(.locate)
        model.capture(custom)
        XCTAssertEqual(backend.operations, [.register(custom), .unregister(custom)])
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertEqual(model.preferences.shortcuts[.locate], custom)
        backend.unavailable.insert(custom)
        model.togglePause()
        XCTAssertFalse(model.isPaused)
        XCTAssertEqual(model.registration[.locate], OSStatus(eventHotKeyExistsErr))
        XCTAssertEqual(model.registration.values.filter { $0 == noErr }.count, 4)
        let jump = try XCTUnwrap(model.preferences.shortcuts[.jump(2)])
        let id = try XCTUnwrap(backend.active[jump])
        backend.receive?(id, true)
        XCTAssertEqual(actions, [.jump(2)])
    }

    @MainActor
    func testResetCancelsRecordingAllowsFirstPressAndRespectsPause() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        model.record(.jump(1))
        model.capture(custom)
        let id = try XCTUnwrap(backend.active[custom])
        backend.receive?(id, true)
        model.record(.locate)
        // Sleeping can interrupt a key press before Carbon delivers the release.
        model.resetInput()
        XCTAssertNil(model.recording)
        backend.receive?(id, true)
        XCTAssertEqual(actions, [.jump(1), .jump(1)])
        model.togglePause()
        model.resetInput()
        XCTAssertTrue(model.isPaused)
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertEqual(model.preferences.shortcuts[.jump(1)], custom)
    }

    @MainActor
    private func setUpScreens(_ count: Int = 3, on model: PointerModel) throws -> DisplayBindingStore {
        let displays = (1...count).map { number in
            DisplaySnapshot(id: UInt32(number), uuid: UUID(), name: "Monitor \(number)",
                            bounds: CGRect(x: (number - 1) * 800, y: 0, width: 800, height: 600),
                            scale: 1)
        }
        var bindings = DisplayBindings()
        bindings.reconcile(with: displays)
        let store = DisplayBindingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        try store.save(bindings)
        model.layout = DisplayLayout(displays: displays, bindings: bindings, primaryHeight: 600)
        return store
    }

    @MainActor
    func testFirstLaunchPersistsCBeforeDisplayDiscoveryAndKeepsItOnRestart() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let saved = try XCTUnwrap(defaults.data(forKey: "PointerPing.preferences.v1"))
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: saved), Preferences())
        XCTAssertFalse(DisplayBindingStore(defaults: defaults).hasRecord)
        _ = try setUpScreens(on: model)
        let restarted = try makeModel(backend)
        restarted.start { _, _ in }
        defer { restarted.stop() }
        XCTAssertEqual(restarted.shortcut(for: .locate), "⌃⌘C")
        XCTAssertNotNil(backend.active[try XCTUnwrap(PointerAction.locate.defaultCombo)])
        XCTAssertNil(backend.active[.legacyLocate])
        XCTAssertEqual(defaults.data(forKey: "PointerPing.preferences.v1"), saved)
    }

    @MainActor
    func testDisplayOnlyUpgradeKeepsZeroUntilExplicitSingleReset() async throws {
        let backend = FakeHotKeyBackend()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        try DisplayBindingStore(defaults: defaults).save(DisplayBindings())
        let model = try makeModel(backend)
        model.start { _, _ in }
        XCTAssertEqual(model.shortcut(for: .locate), "⌃⌘0")
        XCTAssertNil(defaults.object(forKey: "PointerPing.preferences.v1"))
        XCTAssertNotNil(backend.active[.legacyLocate])
        XCTAssertTrue(model.canRestoreShortcut(.locate))
        XCTAssertTrue(model.restoreDefaultShortcut(.locate))
        XCTAssertFalse(model.canRestoreShortcut(.locate))
        XCTAssertNil(backend.active[.legacyLocate])
        XCTAssertEqual(model.shortcut(for: .locate), "⌃⌘C")
        model.stop()
        XCTAssertEqual(try makeModel(backend).preferences, Preferences())
    }

    @MainActor
    func testCorruptRecordsArePreservedAndUsableShortcutsHavePriority() async throws {
        let backend = FakeHotKeyBackend()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let corrupt = Data("{".utf8)
        defaults.set(corrupt, forKey: "PointerPing.displayBindings.v1")
        let unknown = try makeModel(backend)
        XCTAssertNotNil(unknown.storageError)
        XCTAssertEqual(unknown.shortcutCombo(for: .locate), .legacyLocate)
        XCTAssertNil(defaults.object(forKey: "PointerPing.preferences.v1"))
        var saved = Preferences()
        saved.shortcuts[.locate] = custom
        try PreferenceStore(defaults: defaults).save(saved)
        XCTAssertEqual(try makeModel(backend).preferences, saved)
        XCTAssertEqual(defaults.data(forKey: "PointerPing.displayBindings.v1"), corrupt)
        defaults.set(corrupt, forKey: "PointerPing.preferences.v1")
        let failed = try makeModel(backend)
        XCTAssertNotNil(failed.storageError)
        XCTAssertEqual(failed.shortcutCombo(for: .locate), .legacyLocate)
        XCTAssertFalse(failed.restoreDefaultShortcut(.locate))
        XCTAssertEqual(defaults.data(forKey: "PointerPing.preferences.v1"), corrupt)
    }

    @MainActor
    func testSingleRestoreKeepsOtherShortcutsAndPreferencesAndReleasesAutomaticDigit() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        model.start { _, _ in }
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        model.record(.goBack)
        model.capture(fourth)
        model.record(.jump(2))
        model.capture(custom)
        let customID = try XCTUnwrap(backend.active[custom])
        _ = try setUpScreens(4, on: model)
        XCTAssertNil(model.shortcutCombo(for: .jump(4)))
        model.jumpDestination = .lastPosition
        model.highlights.style = .corners
        var expected = model.preferences
        expected.shortcuts[.goBack] = PointerAction.goBack.defaultCombo
        model.record(.locate)
        XCTAssertTrue(model.restoreDefaultShortcut(.goBack))
        XCTAssertNil(model.recording)
        XCTAssertNil(model.shortcutError)
        XCTAssertEqual(model.shortcutCombo(for: .jump(4)), fourth)
        XCTAssertEqual(model.registration[.jump(4)], noErr)
        XCTAssertEqual(model.preferences, expected)
        XCTAssertEqual(backend.active[custom], customID)
        model.stop()
        let restarted = try makeModel(backend)
        XCTAssertEqual(restarted.preferences, expected)
        restarted.start { _, _ in }
        defer { restarted.stop() }
        XCTAssertTrue(restarted.restoreDefaultShortcut(.jump(2)))
        XCTAssertFalse(restarted.hasCustomShortcuts)
        XCTAssertFalse(restarted.restoreDefaultShortcut(.jump(2)))
    }

    @MainActor
    func testSingleResetReactivatesOnlyTheDigitThatWasBorrowedAfterAConflict() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        let fifth = try XCTUnwrap(PointerAction.jump(5).defaultCombo)
        backend.unavailable = [fourth, fifth]
        _ = try setUpScreens(5, on: model)
        model.start { _, _ in }
        defer { model.stop() }
        backend.unavailable.removeAll()
        model.record(.goBack)
        model.capture(fourth)
        XCTAssertNil(model.shortcutCombo(for: .jump(4)))
        XCTAssertTrue(model.restoreDefaultShortcut(.goBack))
        XCTAssertEqual(model.shortcutCombo(for: .jump(4)), fourth)
        XCTAssertNotNil(backend.active[fourth])
        XCTAssertNil(backend.active[fifth])
    }

    @MainActor
    func testPausedResetRetriesARejectedProbeRemovalAndReportsPersistentFailure() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        model.start { _, _ in }
        defer { model.stop() }
        model.record(.locate)
        model.capture(custom)
        model.togglePause()
        backend.failedRemovalsRemaining = 2
        XCTAssertFalse(model.restoreDefaultShortcut(.locate))
        XCTAssertNotNil(model.pauseWarning)
        XCTAssertEqual(model.shortcutCombo(for: .locate), custom)
        // Clear the retired handle, then fail just the first removal of a new probe.
        model.togglePause()
        model.togglePause()
        backend.failedRemovalsRemaining = 1
        XCTAssertTrue(model.restoreDefaultShortcut(.locate))
        XCTAssertNil(model.pauseWarning)
        XCTAssertTrue(backend.active.isEmpty)
    }

    @MainActor
    func testSingleRestoreOfOfflineDigitAndTenthDisplayDropsOnlyTheirOverrides() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        _ = try setUpScreens(10, on: model)
        let layout = try XCTUnwrap(model.layout)
        model.layout = DisplayLayout(displays: Array(layout.displays.prefix(8)),
                                     bindings: layout.bindings, primaryHeight: 600)
        model.start { _, _ in }
        defer { model.stop() }
        let ninth = try XCTUnwrap(PointerAction.jump(9).defaultCombo)
        model.record(.jump(9))
        model.capture(custom)
        model.record(.jump(10))
        model.capture(ninth)
        let before = backend.active
        XCTAssertFalse(model.restoreDefaultShortcut(.jump(9)))
        XCTAssertTrue(model.shortcutError?.contains("10 号屏") == true)
        XCTAssertEqual(backend.active, before)
        backend.removalFailure = try XCTUnwrap(backend.active[ninth])
        XCTAssertFalse(model.restoreDefaultShortcut(.jump(10)))
        XCTAssertEqual(model.preferences.shortcuts[.jump(10)], ninth)
        XCTAssertEqual(backend.active, before)
        backend.removalFailure = nil
        XCTAssertTrue(model.restoreDefaultShortcut(.jump(10)))
        XCTAssertNil(model.registration[.jump(10)])
        XCTAssertEqual(model.shortcut(for: .jump(10)), "未分配")
        XCTAssertFalse(model.canRestoreShortcut(.jump(10)))
        XCTAssertEqual(model.shortcutCombo(for: .jump(9)), custom)
        XCTAssertTrue(model.restoreDefaultShortcut(.jump(9)))
        XCTAssertNil(model.preferences.shortcuts[.jump(9)])
        XCTAssertEqual(model.shortcutCombo(for: .jump(9)), ninth)
        XCTAssertEqual(model.preferences, Preferences())
        XCTAssertEqual(model.layout?.bindings, layout.bindings)
        XCTAssertFalse(model.restoreDefaultShortcut(.jump(11)))
    }

    @MainActor
    func testSingleResetRejectsConflictingSavedCAndStalePreferencesBeforeRegistration() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = PreferenceStore(defaults: defaults)
        let backend = FakeHotKeyBackend()
        let target = try XCTUnwrap(PointerAction.locate.defaultCombo)
        backend.unavailable.insert(target)
        var previous = Preferences.legacy
        previous.shortcuts[.jump(1)] = target
        try store.save(previous)
        let model = try makeModel(backend)
        model.start { _, _ in }
        defer { model.stop() }
        backend.operations.removeAll()
        XCTAssertFalse(model.restoreDefaultShortcut(.locate))
        XCTAssertTrue(model.shortcutError?.contains("1 号屏") == true)
        XCTAssertEqual(model.preferences, previous)
        XCTAssertEqual(try store.load(), previous)
        try store.save(Preferences())
        XCTAssertFalse(model.restoreDefaultShortcut(.jump(1)))
        XCTAssertTrue(model.shortcutError?.contains("偏好已变化") == true)
        XCTAssertEqual(try store.load(), Preferences())
        XCTAssertEqual(model.preferences, previous)
        XCTAssertTrue(backend.operations.isEmpty)
    }

    @MainActor
    func testEditingInAnOlderCopyCannotUndoAnotherCopysLocateChoice() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        model.start { _, _ in }
        defer { model.stop() }
        let store = PreferenceStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        try store.save(.legacy)
        backend.operations.removeAll()
        model.highlights.color = .green
        XCTAssertNotNil(model.storageError)
        model.record(.goBack)
        model.capture(custom)
        XCTAssertNotNil(model.shortcutError)
        XCTAssertTrue(backend.operations.isEmpty)
        XCTAssertEqual(try store.load(), .legacy)
        XCTAssertEqual(model.preferences, Preferences())
    }

    @MainActor
    func testSingleRestoreRejectsUnavailableDefaultAndOnlyProbesWhenPaused() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        model.start { _, _ in }
        defer { model.stop() }
        model.record(.locate)
        model.capture(custom)
        let target = try XCTUnwrap(PointerAction.locate.defaultCombo)
        backend.unavailable.insert(target)
        let before = backend.active
        XCTAssertFalse(model.restoreDefaultShortcut(.locate))
        XCTAssertEqual(backend.active, before)
        model.togglePause()
        XCTAssertFalse(model.restoreDefaultShortcut(.locate))
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertEqual(model.shortcutCombo(for: .locate), custom)
        backend.unavailable.removeAll()
        backend.operations.removeAll()
        XCTAssertTrue(model.restoreDefaultShortcut(.locate))
        XCTAssertEqual(backend.operations, [.register(target), .unregister(target)])
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertTrue(model.isPaused)
        XCTAssertNil(model.registration[.locate])
        model.togglePause()
        XCTAssertNotNil(backend.active[target])
        XCTAssertNil(backend.active[custom])
    }

    @MainActor
    func testRestoreIsUnavailableAtDefaultsIncludingManuallyRestoredExtraDisplay() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        _ = try setUpScreens(4, on: model)
        model.start { _, _ in }
        defer { model.stop() }
        XCTAssertFalse(model.hasCustomShortcuts)
        XCTAssertFalse(model.restoreDefaultShortcuts())

        model.record(.jump(4))
        model.capture(custom)
        XCTAssertTrue(model.hasCustomShortcuts)
        model.record(.jump(4))
        model.capture(try XCTUnwrap(PointerAction.jump(4).defaultCombo))
        XCTAssertNil(model.shortcutError)
        XCTAssertFalse(model.hasCustomShortcuts)
    }

    @MainActor
    func testRestoreReassignsSwappedShortcutsToTheirOriginalActions() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        defer { model.stop() }
        let first = try XCTUnwrap(PointerAction.jump(1).defaultCombo)
        let locate = try XCTUnwrap(PointerAction.locate.defaultCombo)
        model.record(.jump(1))
        model.capture(custom)
        model.record(.locate)
        model.capture(first)
        model.record(.jump(1))
        model.capture(locate)
        XCTAssertEqual(model.shortcutCombo(for: .jump(1)), locate)
        XCTAssertEqual(model.shortcutCombo(for: .locate), first)
        let previousID = try XCTUnwrap(backend.active[first])

        XCTAssertTrue(model.restoreDefaultShortcuts())
        XCTAssertFalse(model.hasCustomShortcuts)
        XCTAssertNil(model.shortcutError)
        backend.receive?(previousID, true)
        XCTAssertTrue(actions.isEmpty)
        backend.receive?(try XCTUnwrap(backend.active[first]), true)
        backend.receive?(try XCTUnwrap(backend.active[locate]), true)
        XCTAssertEqual(actions, [.jump(1), .locate])
    }

    @MainActor
    func testRestoreConflictKeepsAllPreviousBindingsAndSavedShortcuts() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        _ = try setUpScreens(4, on: model)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        defer { model.stop() }
        let other = KeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(optionKey | cmdKey))
        model.record(.locate)
        model.capture(custom)
        model.record(.jump(4))
        model.capture(other)
        let before = model.preferences
        let bindings = Set(backend.active.keys)
        backend.unavailable.insert(try XCTUnwrap(PointerAction.jump(4).defaultCombo))

        XCTAssertFalse(model.restoreDefaultShortcuts())
        XCTAssertTrue(model.shortcutError?.contains("⌃⌘4") == true)
        XCTAssertTrue(model.hasCustomShortcuts)
        XCTAssertEqual(model.preferences, before)
        XCTAssertEqual(try makeModel(backend).preferences, before)
        XCTAssertEqual(Set(backend.active.keys), bindings)
        backend.receive?(try XCTUnwrap(backend.active[custom]), true)
        backend.receive?(try XCTUnwrap(backend.active[other]), true)
        XCTAssertEqual(actions, [.locate, .jump(4)])

        backend.unavailable.removeAll()
        XCTAssertTrue(model.restoreDefaultShortcuts())
        XCTAssertNil(model.shortcutError)
    }

    @MainActor
    func testRestoreWhilePausedKeepsKeysInactiveUntilResume() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        defer { model.stop() }
        model.record(.goBack)
        model.capture(custom)
        model.togglePause()
        let back = try XCTUnwrap(PointerAction.goBack.defaultCombo)
        backend.unavailable.insert(back)
        XCTAssertFalse(model.restoreDefaultShortcuts())
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertEqual(model.shortcutCombo(for: .goBack), custom)
        backend.unavailable.remove(back)
        XCTAssertTrue(model.restoreDefaultShortcuts())
        XCTAssertTrue(model.isPaused)
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertFalse(model.hasCustomShortcuts)
        model.togglePause()
        XCTAssertNil(backend.active[custom])
        backend.receive?(try XCTUnwrap(backend.active[back]), true)
        XCTAssertEqual(actions, [.goBack])
    }

    @MainActor
    func testRestoreRollsBackPartialReleaseAndPreservesHeldKeys() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var events: [PointerAction] = []
        model.start { action, _ in events.append(action) }
        defer { model.stop() }
        let second = KeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(optionKey | cmdKey))
        model.record(.jump(1))
        model.capture(custom)
        model.record(.jump(2))
        model.capture(second)
        let original = model.preferences
        let locate = try XCTUnwrap(PointerAction.locate.defaultCombo)
        let held = try XCTUnwrap(backend.active[locate])
        backend.receive?(held, true)
        backend.removalFailure = try XCTUnwrap(backend.active[second])
        XCTAssertFalse(model.restoreDefaultShortcuts())
        XCTAssertEqual(model.preferences, original)
        XCTAssertEqual(Set(backend.active.keys), Set(original.shortcuts.values))
        backend.receive?(try XCTUnwrap(backend.active[custom]), true)
        backend.removalFailure = nil
        XCTAssertTrue(model.restoreDefaultShortcuts())
        backend.receive?(held, true)
        XCTAssertEqual(events, [.locate, .jump(1)])
    }

    @MainActor
    func testRestoreIncludesOfflineAndTenthDisplayAndPreservesOtherPreferencesAcrossRestart() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let store = try setUpScreens(10, on: model)
        XCTAssertTrue(model.swapNumbers(1, 2))
        let layout = try XCTUnwrap(model.layout)
        model.layout = DisplayLayout(displays: layout.displays.filter { $0.id != 9 },
                                     bindings: layout.bindings, primaryHeight: 600)
        model.start { _, _ in }
        let highlights = HighlightPreferences(automatic: false, color: .purple, duration: 1.2, style: .corners)
        model.highlights = highlights
        model.jumpDestination = .lastPosition
        let ninth = try XCTUnwrap(PointerAction.jump(9).defaultCombo)
        model.record(.jump(9))
        model.capture(custom)
        model.record(.jump(10))
        model.capture(ninth)
        XCTAssertEqual(model.shortcutCombo(for: .jump(10)), ninth)

        XCTAssertTrue(model.restoreDefaultShortcuts())
        for number in 1...9 {
            let action = PointerAction.jump(number)
            XCTAssertEqual(model.shortcutCombo(for: action), action.defaultCombo)
            XCTAssertEqual(model.registration[action], noErr)
        }
        XCTAssertNil(model.shortcutCombo(for: .jump(10)))
        XCTAssertNil(model.registration[.jump(10)])
        XCTAssertNil(backend.active[custom])
        XCTAssertEqual(model.layout?.bindings, layout.bindings)
        model.stop()

        let restarted = try makeModel(backend)
        XCTAssertFalse(restarted.hasCustomShortcuts)
        XCTAssertEqual(restarted.shortcutCombo(for: .jump(9)), ninth)
        XCTAssertNil(restarted.shortcutCombo(for: .jump(10)))
        XCTAssertEqual(restarted.highlights, highlights)
        XCTAssertEqual(restarted.jumpDestination, .lastPosition)
        XCTAssertEqual(try store.load(), layout.bindings)
    }

    @MainActor
    func testHotPlugRegistersOnlyNewNumbersAndKeepsHeldKeysAndOfflineBindings() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        var cursor = CGPoint(x: 100, y: 200)
        var results: [PointerResult] = []
        model.start { [weak model] action, source in
            guard let model else { return }
            results.append(model.perform(action, from: source, read: { cursor },
                                         move: { cursor = $0; return true }))
        }
        defer { model.stop() }
        let original = backend.active
        let firstKey = try XCTUnwrap(PointerAction.jump(1).defaultCombo)
        let first = try XCTUnwrap(original[firstKey])
        backend.receive?(first, true)
        backend.operations.removeAll()
        let store = try setUpScreens(4, on: model)
        let layout = try XCTUnwrap(model.layout)
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        XCTAssertEqual(model.shortcutActions, [.jump(1), .jump(2), .jump(3), .jump(4), .locate, .goBack])
        XCTAssertEqual(backend.operations, [.register(fourth)])
        XCTAssertTrue(original.allSatisfy { backend.active[$0.key] == $0.value })
        backend.receive?(first, true)
        XCTAssertEqual(results.count, 1)
        backend.receive?(first, false)
        let id = try XCTUnwrap(backend.active[fourth])
        backend.receive?(id, true)
        backend.receive?(id, false)
        XCTAssertEqual(cursor, CGPoint(x: 2800, y: 300))
        model.layout = nil
        model.layout = DisplayLayout(displays: Array(layout.displays.prefix(3)),
                                     bindings: layout.bindings, primaryHeight: 600)
        XCTAssertEqual(model.shortcut(for: .jump(4)), "⌃⌘4")
        backend.receive?(id, true)
        backend.receive?(id, false)
        XCTAssertEqual(results.last?.failure, .offline)
        model.layout = layout
        XCTAssertTrue(model.swapNumbers(1, 4))
        XCTAssertEqual(try store.load(), model.layout?.bindings)
        backend.receive?(id, true)
        XCTAssertEqual(cursor, CGPoint(x: 400, y: 300))
        XCTAssertEqual(backend.operations, [.register(fourth)])
    }

    @MainActor
    func testExistingCustomKeyWinsAndFreeingItEnablesTheNewDisplay() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        model.start { _, _ in XCTFail("A recorded key must not jump") }
        defer { model.stop() }
        model.record(.goBack)
        model.capture(fourth)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let saved = defaults.data(forKey: "PointerPing.preferences.v1")
        let id = try XCTUnwrap(backend.active[fourth])
        _ = try setUpScreens(4, on: model)
        XCTAssertEqual(model.shortcut(for: .jump(4)), "未分配")
        XCTAssertEqual(model.shortcutCombo(for: .goBack), fourth)
        XCTAssertEqual(backend.active[fourth], id)
        XCTAssertEqual(defaults.data(forKey: "PointerPing.preferences.v1"), saved)
        model.record(.jump(4))
        backend.receive?(id, true)
        backend.receive?(id, false)
        XCTAssertNotNil(model.shortcutError)
        model.record(.goBack)
        model.capture(custom)
        let newID = try XCTUnwrap(backend.active[fourth])
        XCTAssertNotEqual(newID, id)
        XCTAssertEqual(model.shortcutCombo(for: .jump(4)), fourth)
        model.record(.locate)
        backend.receive?(newID, true)
        XCTAssertNotNil(model.shortcutError)
        XCTAssertEqual(model.shortcut(for: .locate), "⌃⌘C")
    }

    @MainActor
    func testRejectedDefaultCanBeRecordedAndRestoredAlongsideATenthDisplay() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        backend.unavailable.insert(fourth)
        _ = try setUpScreens(10, on: model)
        model.start { _, _ in }
        XCTAssertEqual(model.shortcut(for: .jump(4)), "未分配")
        XCTAssertEqual(model.shortcut(for: .jump(10)), "未分配")
        XCTAssertEqual(model.registration[.jump(4)], OSStatus(eventHotKeyExistsErr))
        XCTAssertNil(model.registration[.jump(10)])
        XCTAssertEqual(backend.active.count, 10)
        model.record(.jump(4))
        model.capture(custom)
        model.record(.jump(4))
        model.capture(fourth)
        XCTAssertNotNil(model.shortcutError)
        XCTAssertEqual(model.shortcutCombo(for: .jump(4)), custom)
        let tenth = KeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(optionKey | cmdKey))
        model.record(.jump(10))
        model.capture(tenth)
        model.stop()
        let restored = try makeModel(backend)
        var actions: [PointerAction] = []
        restored.start { action, _ in actions.append(action) }
        defer { restored.stop() }
        XCTAssertNil(restored.storageError)
        XCTAssertEqual(restored.shortcutActions.count, 12)
        XCTAssertEqual(backend.active.count, 12)
        backend.receive?(try XCTUnwrap(backend.active[custom]), true)
        backend.receive?(try XCTUnwrap(backend.active[tenth]), true)
        XCTAssertEqual(actions, [.jump(4), .jump(10)])
    }

    @MainActor
    func testRejectedDigitStaysUnassignedDuringPauseAndCanBeRetriedOrReplaced() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        let fifth = try XCTUnwrap(PointerAction.jump(5).defaultCombo)
        backend.unavailable = [fourth, fifth]
        _ = try setUpScreens(5, on: model)
        model.start { _, _ in }
        defer { model.stop() }
        model.togglePause()
        XCTAssertEqual(model.shortcut(for: .jump(4)), "未分配")
        XCTAssertEqual(model.shortcut(for: .jump(5)), "未分配")
        model.record(.jump(4))
        model.capture(custom)
        XCTAssertNil(model.registration[.jump(4)])
        XCTAssertEqual(model.shortcutCombo(for: .jump(4)), custom)
        XCTAssertTrue(backend.active.isEmpty)
        backend.unavailable.removeAll()
        model.togglePause()
        XCTAssertNil(backend.active[fourth])
        XCTAssertNotNil(backend.active[custom])
        XCTAssertNotNil(backend.active[fifth])
        XCTAssertEqual(model.shortcutCombo(for: .jump(5)), fifth)
    }

    @MainActor
    func testDisplayConnectedDuringPauseDoesNotRegisterUntilResume() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        model.start { _, _ in XCTFail("Retired key must not dispatch") }
        defer { model.stop() }
        model.togglePause()
        backend.operations.removeAll()
        _ = try setUpScreens(5, on: model)
        XCTAssertTrue(backend.operations.isEmpty)
        XCTAssertTrue(model.registration.isEmpty)
        model.record(.jump(5))
        model.capture(custom)
        XCTAssertTrue(backend.active.isEmpty)
        model.togglePause()
        let id = try XCTUnwrap(backend.active[custom])
        XCTAssertEqual(model.shortcut(for: .jump(4)), "⌃⌘4")
        XCTAssertEqual(backend.active.count, 7)
        model.record(.jump(5))
        _ = try setUpScreens(4, on: model)
        XCTAssertNil(model.recording)
        XCTAssertNil(backend.active[custom])
        XCTAssertNil(model.registration[.jump(5)])
        backend.receive?(id, true)
        XCTAssertEqual(backend.active.count, 6)
    }

    @MainActor
    func testSwitchingBackToCenterClearsOnlyPerDisplayPoints() async throws {
        let model = try makeModel(FakeHotKeyBackend())
        _ = try setUpScreens(on: model)
        var cursor = CGPoint(x: 81, y: 145)
        func send(_ action: PointerAction) -> CGPoint? {
            model.perform(action, from: .shortcut, read: { cursor }, move: { cursor = $0; return true }).point
        }

        XCTAssertEqual(model.jumpDestination, .center)
        XCTAssertEqual(send(.jump(3)), CGPoint(x: 2000, y: 300))
        model.jumpDestination = .lastPosition
        let right = CGPoint(x: 1820, y: 500)
        cursor = right
        // Center mode must not have silently primed the left screen.
        XCTAssertEqual(send(.jump(1)), CGPoint(x: 400, y: 300))
        model.jumpDestination = .center
        XCTAssertTrue(model.hasReturnPoint)
        XCTAssertEqual(send(.goBack), right)
        XCTAssertFalse(model.hasReturnPoint)
        model.jumpDestination = .lastPosition
        cursor = CGPoint(x: 850, y: 120)
        XCTAssertEqual(send(.jump(3)), CGPoint(x: 2000, y: 300))
    }

    @MainActor
    func testRelaunchKeepsDestinationAndBindingsButNoPointerPositions() async throws {
        let model = try makeModel(FakeHotKeyBackend())
        let store = try setUpScreens(on: model)
        let layout = try XCTUnwrap(model.layout)
        model.jumpDestination = .lastPosition
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let saved = defaults.persistentDomain(forName: suite) as NSDictionary?
        var cursor = CGPoint(x: 81, y: 145)
        let result = model.perform(.jump(3), from: .shortcut, read: { cursor }, move: { cursor = $0; return true })
        XCTAssertTrue(result.moved)
        XCTAssertTrue(model.hasReturnPoint)
        XCTAssertEqual(defaults.persistentDomain(forName: suite) as NSDictionary?, saved)
        model.stop()

        let restarted = try makeModel(FakeHotKeyBackend())
        restarted.layout = layout
        XCTAssertEqual(restarted.jumpDestination, .lastPosition)
        XCTAssertEqual(try store.load(), layout.bindings)
        XCTAssertFalse(restarted.hasReturnPoint)
        let first = restarted.perform(.jump(1), from: .shortcut, read: { cursor }, move: { cursor = $0; return true })
        XCTAssertEqual(first.point, CGPoint(x: 400, y: 300))
    }

    @MainActor
    func testSwappingFirstAndThirdPreservesMiddleScreenAndNumberedShortcuts() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend)
        let store = try setUpScreens(on: model)
        let middle = try XCTUnwrap(model.layout?.bindings.entries.first { $0.number == 2 })
        var actions: [PointerAction] = []
        model.start { action, _ in actions.append(action) }
        model.record(.jump(1))
        model.capture(custom)
        let shortcuts = model.preferences.shortcuts
        let id = try XCTUnwrap(backend.active[custom])

        XCTAssertTrue(model.swapNumbers(3, 1))

        XCTAssertNil(model.storageError)
        let layout = try XCTUnwrap(model.layout)
        XCTAssertEqual(layout.bindings.entries.first { $0.number == 2 }, middle)
        XCTAssertEqual(try layout.center(of: 1), CGPoint(x: 2000, y: 300))
        XCTAssertEqual(try layout.center(of: 2), CGPoint(x: 1200, y: 300))
        XCTAssertEqual(try layout.center(of: 3), CGPoint(x: 400, y: 300))
        XCTAssertEqual(try store.load(), layout.bindings)
        XCTAssertEqual(model.preferences.shortcuts, shortcuts)
        backend.receive?(id, true)
        XCTAssertEqual(actions, [.jump(1)])
    }

    @MainActor
    func testDragInsideHostingWindowCommitsOnlyOnValidMouseUp() async throws {
        let model = try makeModel(FakeHotKeyBackend())
        let store = try setUpScreens(on: model)
        let before = try XCTUnwrap(model.layout)
        let rows = Form {
            Section("屏幕编号") { DisplaySwapList(state: model, layout: before) }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 330)
        let host = NSHostingView(rootView: rows)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func dragArea(in view: NSView) -> DisplayDragView? {
            if let area = view as? DisplayDragView { return area }
            for child in view.subviews {
                if let area = dragArea(in: child) { return area }
            }
            return nil
        }
        let handle = try XCTUnwrap(dragArea(in: host))
        let height = handle.bounds.height / 3
        func send(_ type: NSEvent.EventType, at row: CGFloat, x: CGFloat = 465) throws {
            let point = handle.convert(CGPoint(x: x, y: height * (row - 0.5)), to: nil)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            // A hidden NSWindow ignores sendEvent. Hit-test the actual SwiftUI overlay and
            // keep the mouse sequence on the receiving view, just as AppKit does.
            switch type {
            case .leftMouseDown:
                let parent = try XCTUnwrap(host.superview)
                XCTAssertTrue(host.hitTest(parent.convert(point, from: nil)) === handle)
                handle.mouseDown(with: event)
            case .leftMouseDragged: handle.mouseDragged(with: event)
            case .leftMouseUp: handle.mouseUp(with: event)
            default: XCTFail("Unexpected event")
            }
        }

        try send(.leftMouseDown, at: 3)
        try send(.leftMouseDragged, at: 1)
        XCTAssertTrue(window.firstResponder === handle)
        XCTAssertEqual(model.layout, before)
        XCTAssertEqual(try store.load(), before.bindings)
        window.firstResponder?.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape))))
        try send(.leftMouseUp, at: 1)
        XCTAssertEqual(model.layout, before)
        try send(.leftMouseDown, at: 3)
        try send(.leftMouseDragged, at: 1)
        try send(.leftMouseUp, at: 1, x: -5)
        XCTAssertEqual(model.layout, before)
        try send(.leftMouseDown, at: 3, x: 90)
        try send(.leftMouseDragged, at: 1, x: 90)
        try send(.leftMouseUp, at: 1, x: 90)
        var swapped = before.bindings
        XCTAssertTrue(swapped.swapNumbers(1, 3))
        XCTAssertEqual(model.layout?.bindings, swapped)
        XCTAssertEqual(try store.load(), swapped)
    }

    @MainActor
    func testStaleDropCannotOverwriteBindingsChangedDuringDrag() async throws {
        let model = try makeModel(FakeHotKeyBackend())
        let store = try setUpScreens(on: model)
        let original = try XCTUnwrap(model.layout)
        var newer = original.bindings
        XCTAssertTrue(newer.swapNumbers(1, 2))
        try store.save(newer)

        XCTAssertFalse(model.swapNumbers(1, 3))
        XCTAssertNotNil(model.storageError)
        XCTAssertEqual(model.layout, original)
        XCTAssertEqual(try store.load(), newer)
    }
}
