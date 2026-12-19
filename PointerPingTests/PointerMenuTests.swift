import Carbon.HIToolbox
import SwiftUI
import XCTest

final class PointerMenuTests: XCTestCase {
    private let suite = "PointerPingTests.\(UUID().uuidString)"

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
    func testSettingsRenderFourColorsAndCheckmarkInLightAndDarkMode() async throws {
        for scheme in [ColorScheme.light, .dark] {
            let appearance = try XCTUnwrap(NSAppearance(named: scheme == .light ? .aqua : .darkAqua))
            let row = HighlightColorOptions(selection: .constant(.orange))
                .environment(\.colorScheme, scheme)
                .fixedSize()
            let image = try XCTUnwrap(ImageRenderer(content: row).cgImage)
            let bitmap = NSBitmapImageRep(cgImage: image)
            let colors = (0..<bitmap.pixelsWide).compactMap { x in
                bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)
            }
            // Display color profiles can shift channel values. Check for a visible,
            // saturated patch of each hue, not exact RGB bytes.
            for option in HighlightColor.allCases {
                var reference: NSColor?
                appearance.performAsCurrentDrawingAppearance {
                    reference = option.nsColor.usingColorSpace(.sRGB)
                }
                let hue = try XCTUnwrap(reference).hueComponent
                let matches = colors.indices.filter { index in
                    let color = colors[index]
                    return color.alphaComponent > 0.95 && color.saturationComponent > 0.5 &&
                        color.brightnessComponent > 0.5 && abs(color.hueComponent - hue) < 0.04
                }
                XCTAssertGreaterThan(matches.count, 10, "\(scheme) · \(option.rawValue)")
                if option == .orange {
                    let start = try XCTUnwrap(matches.first)
                    let end = try XCTUnwrap(matches.last)
                    XCTAssertTrue(colors[start...end].contains {
                        $0.alphaComponent > 0.9 && $0.saturationComponent < 0.25 && $0.brightnessComponent > 0.9
                    }, "Selected color should have a white checkmark")
                    XCTAssertTrue(colors[..<start].suffix(5).allSatisfy { $0.alphaComponent < 0.5 },
                                  "Selection should not have an outer stroke")
                }
            }
        }
    }

    @MainActor
    private func makeMenu(_ state: PointerModel) throws -> NSMenu {
        guard #available(macOS 14.4, *) else {
            throw XCTSkip("NSHostingMenu is available on macOS 14.4 and later")
        }
        // Menu actions need an AppKit dispatcher even when these tests run alone.
        _ = NSApplication.shared
        let menu = NSHostingMenu(rootView: PointerMenu(state: state))
        menu.update()
        return menu
    }

    @MainActor
    private func item(_ prefix: String, in menu: NSMenu) throws -> NSMenuItem {
        menu.update()
        return try XCTUnwrap(menu.items.first { $0.title.hasPrefix(prefix) },
                             "Expected \(prefix) in \(menu.items.map(\.title))")
    }

    @MainActor
    private func click(_ prefix: String, in menu: NSMenu) async throws {
        let command = try item(prefix, in: menu)
        XCTAssertTrue(command.isEnabled)
        menu.performActionForItem(at: menu.index(of: command))
        await Task.yield()
    }

    private func layout(count: Int = 3) -> DisplayLayout {
        let screens = (1...count).map { number in
            DisplaySnapshot(id: UInt32(number), uuid: UUID(), name: "Monitor \(number)",
                            bounds: CGRect(x: (number - 1) * 800, y: 0, width: 800, height: 600),
                            scale: 1, isBuiltIn: number == 1)
        }
        var bindings = DisplayBindings()
        bindings.reconcile(with: screens)
        return DisplayLayout(displays: screens, bindings: bindings, primaryHeight: 600)
    }

    @MainActor
    func testNewDisplayMenuPicksUpAutomaticAndRecordedShortcuts() async throws {
        let state = try makeModel(FakeHotKeyBackend())
        let online = layout(count: 4)
        var clicks: [PointerAction] = []
        state.start { action, _ in clicks.append(action) }
        defer { state.stop() }
        let menu = try makeMenu(state)
        state.layout = online
        await Task.yield()
        let fourth = try item("跳到 4 号屏", in: menu)
        XCTAssertEqual(fourth.keyEquivalent, "4")
        XCTAssertEqual(fourth.keyEquivalentModifierMask, [.control, .command])
        try await click("跳到 4 号屏", in: menu)
        XCTAssertEqual(clicks, [.jump(4)])

        state.layout = DisplayLayout(displays: Array(online.displays.dropLast()),
                                     bindings: online.bindings, primaryHeight: online.primaryHeight)
        await Task.yield()
        XCTAssertFalse(try item("跳到 4 号屏", in: menu).isEnabled)
        XCTAssertTrue(state.shortcutActions.contains(.jump(4)))
        state.record(.jump(4))
        state.captureKey(UInt16(kVK_ANSI_P), flags: [.option, .command])
        state.layout = online
        await Task.yield()
        let reconnected = try item("跳到 4 号屏", in: menu)
        XCTAssertTrue(reconnected.isEnabled)
        XCTAssertEqual(reconnected.keyEquivalent, "p")
        XCTAssertEqual(reconnected.keyEquivalentModifierMask, [.option, .command])
    }

    @MainActor
    func testUnassignedExtraDisplaysRemainClickableWithoutMenuEquivalents() async throws {
        let backend = FakeHotKeyBackend()
        backend.unavailable.insert(try XCTUnwrap(PointerAction.jump(4).defaultCombo))
        let state = try makeModel(backend)
        state.layout = layout(count: 10)
        var clicks: [PointerAction] = []
        state.start { action, _ in clicks.append(action) }
        defer { state.stop() }
        let menu = try makeMenu(state)
        for number in [4, 10] {
            let title = "跳到 \(number) 号屏"
            XCTAssertEqual(state.shortcut(for: .jump(number)), "未分配")
            XCTAssertTrue(try item(title, in: menu).keyEquivalent.isEmpty)
            try await click(title, in: menu)
        }
        XCTAssertEqual(clicks, [.jump(4), .jump(10)])
        XCTAssertEqual(try item("跳到 9 号屏", in: menu).keyEquivalent, "9")
        state.record(.jump(10))
        state.captureKey(UInt16(kVK_ANSI_P), flags: [.option, .command])
        await Task.yield()
        XCTAssertEqual(try item("跳到 10 号屏", in: menu).keyEquivalent, "p")
        XCTAssertEqual(try item("找到鼠标", in: menu).keyEquivalent, "c")
    }

    @MainActor
    func testRestoreReturnsBlockedDigitToItsDisplayAndUpdatesLiveMenu() async throws {
        let backend = FakeHotKeyBackend()
        let state = try makeModel(backend)
        state.start { _, _ in }
        defer { state.stop() }
        state.record(.locate)
        state.capture(try XCTUnwrap(PointerAction.jump(4).defaultCombo))
        backend.unavailable.insert(try XCTUnwrap(PointerAction.jump(5).defaultCombo))
        state.layout = layout(count: 10)
        state.record(.jump(10))
        state.captureKey(UInt16(kVK_ANSI_P), flags: [.option, .command])
        let menu = try makeMenu(state)
        XCTAssertEqual(try item("找到鼠标", in: menu).keyEquivalent, "4")
        XCTAssertTrue(try item("跳到 4 号屏", in: menu).keyEquivalent.isEmpty)
        XCTAssertEqual(try item("跳到 10 号屏", in: menu).keyEquivalent, "p")

        XCTAssertTrue(state.restoreDefaultShortcuts())
        await Task.yield()
        XCTAssertEqual(try item("找到鼠标", in: menu).keyEquivalent, "c")
        XCTAssertEqual(try item("跳到 4 号屏", in: menu).keyEquivalent, "4")
        XCTAssertTrue(try item("跳到 5 号屏", in: menu).keyEquivalent.isEmpty)
        XCTAssertTrue(try item("跳到 10 号屏", in: menu).keyEquivalent.isEmpty)
    }

    @MainActor
    func testLegacyLocateMenuKeepsZeroUntilSingleResetAndHidesEquivalentWhileRecording() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        try PreferenceStore(defaults: defaults).save(.legacy)
        let state = try makeModel(FakeHotKeyBackend())
        state.start { _, _ in }
        defer { state.stop() }
        let menu = try makeMenu(state)
        let title = PointerAction.locate.title(for: .center)
        XCTAssertEqual(try item(title, in: menu).keyEquivalent, "0")
        state.record(.goBack)
        await Task.yield()
        XCTAssertTrue(try item(title, in: menu).keyEquivalent.isEmpty)
        XCTAssertTrue(state.restoreDefaultShortcut(.locate))
        await Task.yield()
        XCTAssertEqual(try item(title, in: menu).keyEquivalent, "c")
        XCTAssertEqual(try item(title, in: menu).keyEquivalentModifierMask, [.control, .command])
    }

    @MainActor
    func testUnavailableDefaultLocateDoesNotClaimAnotherKeyAndMenuClickStillWorks() async throws {
        let backend = FakeHotKeyBackend()
        backend.unavailable.insert(try XCTUnwrap(PointerAction.locate.defaultCombo))
        let state = try makeModel(backend)
        var clicks: [PointerAction] = []
        state.start { action, _ in clicks.append(action) }
        defer { state.stop() }
        let menu = try makeMenu(state)
        let locate = try item("找到鼠标", in: menu)
        XCTAssertTrue(locate.title.contains("⌃⌘C 注册失败"))
        XCTAssertTrue(locate.keyEquivalent.isEmpty)
        XCTAssertEqual(backend.active.count, 4)
        XCTAssertNil(backend.active[.legacyLocate])
        try await click("找到鼠标", in: menu)
        XCTAssertEqual(clicks, [.locate])
        XCTAssertEqual(state.preferences, Preferences())
    }

    @MainActor
    func testActionMenuHasOneRowPerDisplayAndNativeShortcuts() async throws {
        let state = try makeModel(FakeHotKeyBackend())
        state.layout = layout()
        state.start { _, _ in }
        let menu = try makeMenu(state)
        let entries = menu.items.filter { !$0.isSeparatorItem }
        XCTAssertEqual(entries.map(\.title), [
            "PointerPing", "跳到 1 号屏 · 内建显示器", "跳到 2 号屏 · Monitor 2", "跳到 3 号屏 · Monitor 3",
            "找到鼠标", "返回上次位置", "设置…", "暂停快捷键", "退出 PointerPing"
        ])
        for (command, key) in zip(entries.dropFirst(), ["1", "2", "3", "c", "\u{60}"]) {
            XCTAssertEqual(command.keyEquivalent, key)
            XCTAssertEqual(command.keyEquivalentModifierMask, [.control, .command])
        }
        XCTAssertTrue(try item("跳到 1", in: menu).isEnabled)
        XCTAssertFalse(try item("返回", in: menu).isEnabled)
        XCTAssertEqual(try item("设置", in: menu).keyEquivalent, ",")
        XCTAssertEqual(try item("退出", in: menu).keyEquivalent, "q")
    }

    @MainActor
    func testCustomShortcutAndPauseKeepMenuClicksAvailable() async throws {
        let backend = FakeHotKeyBackend()
        let state = try makeModel(backend)
        state.layout = layout()
        var clicks: [PointerAction] = []
        state.start { action, _ in clicks.append(action) }
        let menu = try makeMenu(state)
        state.record(.locate)
        state.captureKey(UInt16(kVK_Escape), flags: [])
        XCTAssertNil(state.recording)
        XCTAssertNil(state.shortcutError)
        state.record(.locate)
        state.captureKey(UInt16(kVK_ANSI_P), flags: [])
        XCTAssertNotNil(state.shortcutError)
        XCTAssertEqual(state.shortcut(for: .locate), "⌃⌘C")
        state.record(.locate)
        state.captureKey(UInt16(kVK_ANSI_P), flags: [.option, .command])
        await Task.yield()
        let locate = try item("找到鼠标", in: menu)
        XCTAssertEqual(locate.keyEquivalent, "p")
        XCTAssertEqual(locate.keyEquivalentModifierMask, [.option, .command])
        try await click("暂停快捷键", in: menu)
        XCTAssertTrue(backend.active.isEmpty)
        XCTAssertTrue(try item("找到鼠标", in: menu).keyEquivalent.isEmpty)
        XCTAssertTrue(try item("跳到 3", in: menu).keyEquivalent.isEmpty)
        try await click("跳到 3", in: menu)
        try await click("找到鼠标", in: menu)
        XCTAssertEqual(clicks, [.jump(3), .locate])
        try await click("恢复快捷键", in: menu)
        XCTAssertEqual(try item("找到鼠标", in: menu).keyEquivalent, "p")
        XCTAssertEqual(backend.active.count, 5)
    }

    @MainActor
    func testFailedHotKeyCanStillBeClickedAndRecoveryClearsWarning() async throws {
        let backend = FakeHotKeyBackend()
        backend.unavailable.insert(try XCTUnwrap(PointerAction.jump(2).defaultCombo))
        let state = try makeModel(backend)
        state.layout = layout()
        var clicks: [PointerAction] = []
        state.start { action, _ in clicks.append(action) }
        let menu = try makeMenu(state)
        let conflict = try item("跳到 2", in: menu)
        XCTAssertTrue(conflict.title.contains("注册失败"))
        XCTAssertTrue(conflict.title.contains("⌃⌘2"))
        XCTAssertTrue(conflict.keyEquivalent.isEmpty)
        XCTAssertEqual(try item("跳到 3", in: menu).keyEquivalent, "3")
        try await click("跳到 2", in: menu)
        XCTAssertEqual(clicks, [.jump(2)])
        backend.unavailable.removeAll()
        state.togglePause()
        state.togglePause()
        await Task.yield()
        XCTAssertFalse(try item("跳到 2", in: menu).title.contains("注册失败"))
        XCTAssertEqual(try item("跳到 2", in: menu).keyEquivalent, "2")
    }

    @MainActor
    func testMenuRefreshesAfterLaunchDisconnectAndReconnect() async throws {
        let state = try makeModel(FakeHotKeyBackend())
        state.start { _, _ in }
        let menu = try makeMenu(state)
        XCTAssertTrue(menu.items.contains { $0.title == "正在识别显示器…" })
        let online = layout()
        state.layout = online
        await Task.yield()
        XCTAssertTrue(try item("跳到 2", in: menu).isEnabled)
        XCTAssertFalse(menu.items.contains { $0.title == "正在识别显示器…" })
        state.layout = DisplayLayout(displays: [online.displays[0], online.displays[2]],
                                     bindings: online.bindings, primaryHeight: 600)
        await Task.yield()
        let offline = try item("跳到 2", in: menu)
        XCTAssertEqual(offline.title, "跳到 2 号屏 · Monitor 2（离线）")
        XCTAssertFalse(offline.isEnabled)
        XCTAssertTrue(try item("跳到 3", in: menu).isEnabled)
        state.layout = online
        await Task.yield()
        XCTAssertTrue(try item("跳到 2", in: menu).isEnabled)
        XCTAssertFalse(try item("跳到 2", in: menu).title.contains("离线"))
    }

    @MainActor
    func testKeypadShortcutIsNamedWithoutClaimingNumberRow() async throws {
        let state = try makeModel(FakeHotKeyBackend())
        state.start { _, _ in }
        let menu = try makeMenu(state)
        state.record(.locate)
        state.captureKey(UInt16(kVK_ANSI_Keypad0), flags: [.control, .command, .numericPad])
        await Task.yield()
        let command = try item("找到鼠标", in: menu)
        XCTAssertTrue(command.isEnabled)
        XCTAssertTrue(command.title.contains("⌃⌘小键盘 0"))
        XCTAssertTrue(command.keyEquivalent.isEmpty)
    }

    @MainActor
    func testDisplaySwapUpdatesNamesButKeepsShortcutAndCommandOnNumber() async throws {
        let state = try makeModel(FakeHotKeyBackend())
        let screens = layout()
        let store = DisplayBindingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        try store.save(screens.bindings)
        state.layout = screens
        var clicks: [PointerAction] = []
        state.start { action, _ in clicks.append(action) }
        let menu = try makeMenu(state)
        XCTAssertTrue(state.swapNumbers(1, 3))
        await Task.yield()
        XCTAssertEqual(try item("跳到 1 号屏 · Monitor 3", in: menu).keyEquivalent, "1")
        XCTAssertEqual(try item("跳到 3 号屏 · 内建显示器", in: menu).keyEquivalent, "3")
        try await click("跳到 1", in: menu)
        XCTAssertEqual(clicks, [.jump(1)])
    }

    @MainActor
    func testMenuCanUseSavedLandingWithoutOverwritingDepartureWithMenuCoordinates() async throws {
        let backend = FakeHotKeyBackend()
        let state = try makeModel(backend)
        state.layout = layout()
        state.jumpDestination = .lastPosition
        let left = CGPoint(x: 120, y: 250)
        let right = CGPoint(x: 1825, y: 80)
        var cursor = left
        state.start { [weak state] action, source in
            _ = state?.perform(action, from: source, read: { cursor }, move: { cursor = $0; return true })
        }
        defer { state.stop() }
        let menu = try makeMenu(state)
        func press(_ action: PointerAction) throws {
            let key = try XCTUnwrap(state.preferences.shortcuts[action])
            let id = try XCTUnwrap(backend.active[key])
            backend.receive?(id, true)
            backend.receive?(id, false)
        }
        try press(.jump(3))
        cursor = right
        try press(.jump(1))
        XCTAssertEqual(cursor, left)

        cursor = CGPoint(x: 670, y: 15)
        try await click("跳到 3", in: menu)
        XCTAssertEqual(cursor, right)
        try press(.jump(1))
        XCTAssertEqual(cursor, left)
    }

    func testJumpDescriptionsRespectTheSelectedDestination() {
        let jump = PointerAction.jump(2)
        let result = PointerResult(point: CGPoint(x: 1180, y: 115), moved: true)
        XCTAssertEqual(jump.title(for: .center), "跳到 2 号屏中央")
        XCTAssertEqual(jump.message(for: result, jumpDestination: .center), "已到达 2 号屏中心")
        XCTAssertEqual(jump.title(for: .lastPosition), "跳到 2 号屏")
        XCTAssertEqual(jump.message(for: result, jumpDestination: .lastPosition), "已到达 2 号屏")
    }

    @MainActor
    func testHotKeysAndMenuShareTheSameOneStepReturn() async throws {
        let backend = FakeHotKeyBackend()
        let state = try makeModel(backend)
        state.layout = layout()
        let origin = CGPoint(x: 80, y: 120)
        var cursor = origin
        var moves: [CGPoint] = []
        state.start { [weak state] action, source in
            _ = state?.perform(action, from: source, read: { cursor }, move: { point in
                cursor = point
                moves.append(point)
                return true
            })
        }
        let menu = try makeMenu(state)
        func press(_ action: PointerAction) throws {
            let key = try XCTUnwrap(action.defaultCombo)
            let id = try XCTUnwrap(backend.active[key])
            backend.receive?(id, true)
            backend.receive?(id, false)
        }

        try press(.jump(3))
        await Task.yield()
        XCTAssertTrue(try item("返回", in: menu).isEnabled)
        try await click("找到鼠标", in: menu)
        XCTAssertEqual(moves.count, 1)
        try await click("返回", in: menu)
        XCTAssertEqual(cursor, origin)
        XCTAssertFalse(try item("返回", in: menu).isEnabled)
        try await click("跳到 2", in: menu)
        XCTAssertTrue(try item("返回", in: menu).isEnabled)
        try press(.goBack)
        await Task.yield()
        XCTAssertEqual(moves, [CGPoint(x: 2000, y: 300), origin, CGPoint(x: 1200, y: 300), origin])
        XCTAssertFalse(try item("返回", in: menu).isEnabled)
    }
}
