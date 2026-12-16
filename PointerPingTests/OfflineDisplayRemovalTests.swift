import Carbon.HIToolbox
import SwiftUI
import XCTest

final class OfflineDisplayRemovalTests: XCTestCase {
    private let suite = "PointerPingTests.\(UUID().uuidString)"
    private let screens = (1...5).map { number in
        DisplaySnapshot(id: UInt32(number), uuid: UUID(), name: "Monitor \(number)",
                        bounds: CGRect(x: (number - 1) * 800, y: 0, width: 800, height: 600), scale: 1)
    }
    private var live: [DisplaySnapshot]?
    private let custom = KeyCombo(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(optionKey | cmdKey))

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @MainActor
    private func makeModel(_ backend: FakeHotKeyBackend, offline: Int) throws -> PointerModel {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        var bindings = DisplayBindings()
        bindings.reconcile(with: screens)
        try DisplayBindingStore(defaults: defaults).save(bindings)
        let online = screens.filter { $0.id != offline }
        live = online
        let model = PointerModel(defaults: defaults, hotKeys: GlobalHotKeys(backend: backend),
                                 currentScreens: { [weak self] in self?.live })
        model.layout = DisplayLayout(displays: online, bindings: bindings, primaryHeight: 600)
        return model
    }

    @MainActor
    func testRemoveExtraDisplayRetiresItsKeyAndReturnPointAndPersistsAcrossRestart() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend, offline: 4)
        let offline = try XCTUnwrap(model.layout)
        let entry = offline.bindings.entries[3]
        model.start { _, _ in XCTFail("Retired shortcut fired") }
        model.layout = DisplayLayout(displays: screens, bindings: offline.bindings, primaryHeight: 600)
        var cursor = CGPoint(x: 2480, y: 35)
        _ = model.perform(.jump(1), from: .shortcut, read: { cursor }, move: { cursor = $0; return true })
        XCTAssertTrue(model.hasReturnPoint)
        model.layout = offline
        model.record(.jump(4))
        model.capture(custom)
        let oldID = try XCTUnwrap(backend.active[custom])
        let others = backend.active.filter { $0.key != custom }
        model.record(.jump(4))
        XCTAssertTrue(model.removeOfflineDisplay(entry))
        XCTAssertFalse(model.hasReturnPoint)
        XCTAssertNil(model.recording)
        XCTAssertNil(model.storageError)
        XCTAssertNil(model.registration[.jump(4)])
        XCTAssertFalse(model.shortcutActions.contains(.jump(4)))
        XCTAssertEqual(backend.active, others)
        backend.receive?(oldID, true)
        model.stop()

        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let restored = PointerModel(defaults: defaults, hotKeys: GlobalHotKeys(backend: backend))
        restored.start { _, _ in }
        defer { restored.stop() }
        XCTAssertNil(restored.preferences.shortcuts[.jump(4)])
        XCTAssertFalse(restored.shortcutActions.contains(.jump(4)))
        XCTAssertNil(backend.active[custom])
        let bindings = try DisplayBindingStore(defaults: defaults).load()
        XCTAssertEqual(bindings.entries, offline.bindings.entries.filter { $0 != entry })
        var updated = bindings
        updated.reconcile(with: screens)
        restored.layout = DisplayLayout(displays: screens, bindings: updated, primaryHeight: 600)
        XCTAssertEqual(restored.shortcut(for: .jump(4)), "⌃⌘4")
        XCTAssertEqual(restored.registration[.jump(4)], noErr)
    }

    @MainActor
    func testRemovingAutomaticFourthShortcutUpdatesLiveMenuWithoutRenumberingFifth() async throws {
        guard #available(macOS 14.4, *) else { throw XCTSkip("Requires NSHostingMenu") }
        _ = NSApplication.shared
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend, offline: 4)
        model.start { _, _ in }
        defer { model.stop() }
        let menu = NSHostingMenu(rootView: PointerMenu(state: model))
        menu.update()
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        let entry = try XCTUnwrap(model.layout?.bindings.entries[3])
        XCTAssertTrue(menu.items.contains { $0.title.hasPrefix("跳到 4 号屏") && !$0.isEnabled })
        XCTAssertNotNil(backend.active[fourth])
        backend.operations.removeAll()
        XCTAssertTrue(model.removeOfflineDisplay(entry))
        await Task.yield()
        menu.update()
        XCTAssertEqual(backend.operations, [.unregister(fourth)])
        XCTAssertFalse(menu.items.contains { $0.title.hasPrefix("跳到 4 号屏") })
        XCTAssertTrue(menu.items.contains { $0.title.hasPrefix("跳到 5 号屏") && $0.keyEquivalent == "5" })
        XCTAssertEqual(model.shortcutActions, [.jump(1), .jump(2), .jump(3), .jump(5), .locate, .goBack])
    }

    @MainActor
    func testRemovingBaseDisplayKeepsItsCustomKeyAndReusesOnlyTheGap() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend, offline: 2)
        model.start { _, _ in }
        defer { model.stop() }
        model.record(.jump(2))
        model.capture(custom)
        let original = backend.active
        let layout = try XCTUnwrap(model.layout)
        let entry = layout.bindings.entries[1]
        XCTAssertTrue(model.removeOfflineDisplay(entry))
        XCTAssertEqual(backend.active, original)
        XCTAssertEqual(model.shortcutCombo(for: .jump(2)), custom)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        var saved = try DisplayBindingStore(defaults: defaults).load()
        XCTAssertEqual(saved.entries.map(\.number), [1, 3, 4, 5])
        let newcomer = DisplaySnapshot(id: 20, uuid: UUID(), name: "New monitor",
                                       bounds: screens[1].bounds, scale: 2)
        saved.reconcile(with: layout.displays + [newcomer])
        XCTAssertEqual(saved.entries[1].uuid, newcomer.uuid)
        XCTAssertEqual(saved.entries.filter { $0.number != 2 }, layout.bindings.entries.filter { $0 != entry })
    }

    @MainActor
    func testRemovalDuringPauseDoesNotReinstallOrResurrectTheDefault() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend, offline: 4)
        let fourth = try XCTUnwrap(PointerAction.jump(4).defaultCombo)
        backend.unavailable.insert(fourth)
        model.start { _, _ in }
        defer { model.stop() }
        model.togglePause()
        backend.operations.removeAll()
        let entry = try XCTUnwrap(model.layout?.bindings.entries[3])
        XCTAssertTrue(model.removeOfflineDisplay(entry))
        XCTAssertTrue(backend.operations.isEmpty)
        XCTAssertNil(model.registration[.jump(4)])
        backend.unavailable.removeAll()
        model.togglePause()
        XCTAssertNil(backend.active[fourth])
        XCTAssertEqual(backend.active.count, 6)
    }

    @MainActor
    func testOnlineReconnectedAndUncertainScreensCannotBeRemoved() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend, offline: 4)
        model.start { _, _ in }
        defer { model.stop() }
        let layout = try XCTUnwrap(model.layout)
        let original = backend.active
        let offline = layout.bindings.entries[3]
        XCTAssertEqual(layout.bindings.entries.filter(layout.canRemove), [offline])
        XCTAssertFalse(model.removeOfflineDisplay(layout.bindings.entries[0]))
        let unknown = DisplaySnapshot(id: 4, uuid: nil, name: "Unknown", bounds: screens[3].bounds, scale: 1)
        for snapshot: [DisplaySnapshot]? in [nil, [], screens, [screens[0], screens[0]], [unknown]] {
            live = snapshot
            XCTAssertFalse(model.removeOfflineDisplay(offline))
            let invalid = DisplayLayout(displays: snapshot ?? [], bindings: layout.bindings, primaryHeight: 600)
            XCTAssertFalse(invalid.canRemove(offline))
        }
        XCTAssertEqual(model.layout, layout)
        XCTAssertEqual(backend.active, original)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(try DisplayBindingStore(defaults: defaults).load(), layout.bindings)
    }

    @MainActor
    private func displayList(_ model: PointerModel, _ layout: DisplayLayout) -> some View {
        Form {
            Section("屏幕编号") { DisplaySwapList(state: model, layout: layout) }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 400)
    }

    @MainActor
    private func dragArea(in view: NSView) -> DisplayDragView? {
        if let area = view as? DisplayDragView { return area }
        for child in view.subviews {
            if let area = dragArea(in: child) { return area }
        }
        return nil
    }

    @MainActor
    func testOnlyOfflineRowOffersHoverAndMenuRemovalWithoutBlockingDrag() async throws {
        _ = NSApplication.shared
        let model = try makeModel(FakeHotKeyBackend(), offline: 4)
        let layout = try XCTUnwrap(model.layout)
        let host = NSHostingView(rootView: displayList(model, layout))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let area = try XCTUnwrap(dragArea(in: host))
        let buttons = area.subviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(buttons.map(\.tag), [4])
        let button = try XCTUnwrap(buttons.first)
        XCTAssertTrue(button.isHidden)
        XCTAssertTrue(button.title.isEmpty)
        XCTAssertEqual(button.imagePosition, .imageOnly)
        XCTAssertNotNil(button.image)
        XCTAssertTrue(button.target === area)
        XCTAssertNotNil(button.action)
        let parent = try XCTUnwrap(host.superview)
        let step = area.bounds.height / CGFloat(layout.bindings.entries.count)
        let y = step * 3.5
        func hit(_ x: CGFloat) -> NSView? {
            host.hitTest(parent.convert(CGPoint(x: x, y: y), from: area))
        }
        func event(_ type: NSEvent.EventType, x: CGFloat = 90, row: Int = 4) throws -> NSEvent {
            let point = CGPoint(x: x, y: step * (CGFloat(row) - 0.5))
            return try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: area.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }

        let offline = layout.bindings.entries[3]
        var requests: [DisplayBindings.Entry] = []
        area.requestRemoval = { requests.append($0) }
        XCTAssertTrue(hit(button.frame.midX) === area)
        XCTAssertNil(area.menu(for: try event(.rightMouseDown, row: 3)))
        let menu = try XCTUnwrap(area.menu(for: try event(.rightMouseDown)))
        XCTAssertEqual(menu.items.count, 1)
        let item = try XCTUnwrap(menu.items.first)
        XCTAssertEqual(item.title, "移除离线屏幕…")
        XCTAssertTrue(item.isEnabled)
        menu.performActionForItem(at: 0)
        XCTAssertEqual(requests, [offline])

        area.mouseMoved(with: try event(.mouseMoved))
        XCTAssertFalse(button.isHidden)
        XCTAssertEqual(button.contentTintColor, .secondaryLabelColor)
        XCTAssertLessThan(button.frame.maxX, area.bounds.maxX - 58)
        XCTAssertTrue(hit(button.frame.midX) === button)
        XCTAssertTrue(hit(area.bounds.maxX - 58) === area) // Former “移除…” button.
        XCTAssertTrue(hit(area.bounds.maxX - 12) === area)
        XCTAssertTrue(hit(90) === area)
        area.mouseMoved(with: try event(.mouseMoved, x: button.frame.midX))
        XCTAssertEqual(button.contentTintColor, .systemRed)
        XCTAssertEqual(button.menu(for: try event(.rightMouseDown, x: button.frame.midX))?.items.first?.title,
                       "移除离线屏幕…")
        button.performClick(nil)
        XCTAssertEqual(requests, [offline, offline])

        area.mouseMoved(with: try event(.mouseMoved, row: 3))
        XCTAssertTrue(button.isHidden)
        XCTAssertTrue(hit(button.frame.midX) === area)
        area.mouseMoved(with: try event(.mouseMoved))
        XCTAssertFalse(button.isHidden)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertTrue(button.isHidden)
        area.mouseMoved(with: try event(.mouseMoved))
        area.mouseDown(with: try event(.leftMouseDown))
        area.mouseDragged(with: try event(.leftMouseDragged, row: 3))
        XCTAssertTrue(button.isHidden)
        XCTAssertNil(area.menu(for: try event(.rightMouseDown)))
        area.cancelOperation(nil)
        area.mouseUp(with: try event(.leftMouseUp, row: 3))
        XCTAssertEqual(requests, [offline, offline])
        XCTAssertEqual(model.layout, layout)
    }

    @MainActor
    func testOpenRemovalMenuBecomesInertWhenDisplayReconnects() async throws {
        _ = NSApplication.shared
        let model = try makeModel(FakeHotKeyBackend(), offline: 4)
        let layout = try XCTUnwrap(model.layout)
        let host = NSHostingView(rootView: displayList(model, layout))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let area = try XCTUnwrap(dragArea(in: host))
        let button = try XCTUnwrap(area.subviews.compactMap { $0 as? NSButton }.first)
        let point = area.convert(CGPoint(x: button.frame.midX, y: button.frame.midY), to: nil)
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        let menu = try XCTUnwrap(area.menu(for: click))
        live = screens
        let connected = DisplayLayout(displays: screens, bindings: layout.bindings, primaryHeight: 600)
        model.layout = connected
        host.rootView = displayList(model, connected)
        host.layoutSubtreeIfNeeded()
        let updated = try XCTUnwrap(dragArea(in: host))
        XCTAssertTrue(updated === area)
        XCTAssertNil(button.superview)
        XCTAssertNil(updated.menu(for: click))
        updated.requestRemoval = { _ in XCTFail("Stale menu requested removal after reconnection") }
        menu.performActionForItem(at: 0)
        XCTAssertEqual(model.layout, connected)
    }

    @MainActor
    func testStaleConfirmationAndUnregisterFailurePreserveBothStoresAndShortcut() async throws {
        let backend = FakeHotKeyBackend()
        let model = try makeModel(backend, offline: 4)
        var events: [PointerAction] = []
        model.start { action, _ in events.append(action) }
        defer { model.stop() }
        let layout = try XCTUnwrap(model.layout)
        let entry = layout.bindings.entries[3]
        model.record(.jump(4))
        model.capture(custom)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = DisplayBindingStore(defaults: defaults)
        var changed = layout.bindings
        changed.swapNumbers(4, 5)
        try store.save(changed)
        XCTAssertFalse(model.removeOfflineDisplay(entry))
        XCTAssertEqual(try store.load(), changed)
        try store.save(layout.bindings)
        let id = try XCTUnwrap(backend.active[custom])
        backend.removalFailure = id
        XCTAssertFalse(model.removeOfflineDisplay(entry))
        XCTAssertNotNil(model.storageError)
        XCTAssertEqual(try store.load(), layout.bindings)
        XCTAssertEqual(try PreferenceStore(defaults: defaults).load().shortcuts[.jump(4)], custom)
        XCTAssertEqual(model.shortcutCombo(for: .jump(4)), custom)
        backend.receive?(id, true)
        XCTAssertEqual(events, [.jump(4)])
        backend.removalFailure = nil
        XCTAssertTrue(model.removeOfflineDisplay(entry))
        XCTAssertNil(model.storageError)
    }
}
