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
    func testSettingsPauseAndShortcutTitlesReflectCurrentBindings() async throws {
        guard #available(macOS 14.4, *) else {
            throw XCTSkip("NSHostingMenu is available on macOS 14.4 and later")
        }
        let state = try makeModel(FakeHotKeyBackend())
        state.start { _ in }
        let menu = NSHostingMenu(rootView: PointerMenu(state: state))
        func titles() -> [String] {
            menu.update()
            return menu.items.map(\.title)
        }
        let initial = titles()
        XCTAssertTrue(initial.contains("设置…"))
        XCTAssertTrue(initial.contains("暂停快捷键"))
        XCTAssertTrue(initial.contains("退出 PointerPing"))
        XCTAssertFalse(initial.contains("光圈（仅本次运行）"))
        state.record(.locate)
        state.captureKey(UInt16(kVK_Escape), flags: [])
        XCTAssertNil(state.recording)
        XCTAssertNil(state.shortcutError)
        state.record(.locate)
        state.captureKey(UInt16(kVK_ANSI_P), flags: [])
        XCTAssertNotNil(state.shortcutError)
        XCTAssertEqual(state.shortcut(for: .locate), "⌃⌘0")
        state.record(.locate)
        state.captureKey(UInt16(kVK_ANSI_P), flags: [.option, .command])
        state.togglePause()
        await Task.yield()
        let paused = titles()
        XCTAssertTrue(paused.contains("⌥⌘P　原地定位"))
        XCTAssertTrue(paused.contains("恢复快捷键"))
        XCTAssertTrue(paused.contains("快捷键已暂停"))
        XCTAssertFalse(paused.contains("暂停快捷键"))
        state.togglePause()
        await Task.yield()
        XCTAssertTrue(titles().contains("暂停快捷键"))
        XCTAssertTrue(titles().contains("快捷键已就绪 5/5"))
    }

    @MainActor
    func testSingleConflictStaysVisibleAfterAnotherAction() async throws {
        let backend = FakeHotKeyBackend()
        backend.unavailable.insert(try XCTUnwrap(PointerAction.jump(2).defaultCombo))
        let state = try makeModel(backend)
        state.start { _ in }
        XCTAssertEqual(state.status, "快捷键已就绪 4/5")
        state.status = PointerAction.locate.message(for: PointerResult(point: .zero))
        let labels = PointerAction.defaults.map { state.menuLabel(for: $0) }
        XCTAssertEqual(labels.filter { $0.contains("注册失败") },
                       ["⌃⌘2　跳到 2 号屏中央 · 注册失败（\(eventHotKeyExistsErr)）"])
        backend.unavailable.removeAll()
        state.togglePause()
        state.togglePause()
        XCTAssertEqual(state.status, "快捷键已就绪 5/5")
        XCTAssertFalse(state.menuLabel(for: .jump(2)).contains("注册失败"))
    }

    @MainActor
    func testMenuRefreshesAfterLaunchDisconnectAndReconnect() async throws {
        guard #available(macOS 14.4, *) else {
            throw XCTSkip("NSHostingMenu is available on macOS 14.4 and later")
        }
        let state = try makeModel(FakeHotKeyBackend())
        let menu = NSHostingMenu(rootView: PointerMenu(state: state))
        func titles() -> [String] {
            menu.update()
            return menu.items.map(\.title)
        }
        XCTAssertTrue(titles().contains("正在识别显示器…"))

        let screens = (1...3).map { number in
            DisplaySnapshot(id: UInt32(number), uuid: UUID(), name: "Monitor \(number)",
                            bounds: CGRect(x: (number - 1) * 800, y: 0, width: 800, height: 600),
                            scale: 1)
        }
        var bindings = DisplayBindings()
        bindings.reconcile(with: screens)
        func update(_ current: [DisplaySnapshot]) async -> [String] {
            let layout = DisplayLayout(displays: current, bindings: bindings, primaryHeight: 600)
            state.layout = layout
            await Task.yield()
            return titles()
        }

        state.status = "快捷键已就绪"
        let online = await update(screens)
        XCTAssertFalse(online.contains("正在识别显示器…"))
        XCTAssertTrue(online.contains("快捷键已就绪"))
        XCTAssertTrue(online.contains("2 号 · Monitor 2 · 在线 · 800 × 600"))

        let offline = await update([screens[0], screens[2]])
        XCTAssertTrue(offline.contains("2 号 · Monitor 2 · 离线"))
        XCTAssertTrue(offline.contains("3 号 · Monitor 3 · 在线 · 800 × 600"))
        XCTAssertFalse(offline.contains("2 号 · Monitor 2 · 在线 · 800 × 600"))
        let restored = await update(screens)
        XCTAssertEqual(restored, online)
    }
}
