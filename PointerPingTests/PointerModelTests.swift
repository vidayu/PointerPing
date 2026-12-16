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
    private func setUpThreeScreens(on model: PointerModel) throws -> DisplayBindingStore {
        let displays = (1...3).map { number in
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
    func testSwitchingBackToCenterClearsOnlyPerDisplayPoints() async throws {
        let model = try makeModel(FakeHotKeyBackend())
        _ = try setUpThreeScreens(on: model)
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
        let store = try setUpThreeScreens(on: model)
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
        let store = try setUpThreeScreens(on: model)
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
        let store = try setUpThreeScreens(on: model)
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
        let store = try setUpThreeScreens(on: model)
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
