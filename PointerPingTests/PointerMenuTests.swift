import SwiftUI
import XCTest

final class PointerMenuTests: XCTestCase {
    @MainActor
    func testHighlightMenuReflectsCurrentSessionOnly() async throws {
        guard #available(macOS 14.4, *) else {
            throw XCTSkip("NSHostingMenu is available on macOS 14.4 and later")
        }
        let state = PointerMenuState()
        let menu = NSHostingMenu(rootView: PointerMenu(state: state))
        func checkedTitles() throws -> [String] {
            menu.update()
            let options = try XCTUnwrap(menu.item(withTitle: "光圈（仅本次运行）")?.submenu)
            options.update()
            return options.items.filter { $0.state == .on }.map(\.title)
        }
        XCTAssertEqual(try checkedTitles(), ["跳屏和返回时自动高亮", "蓝色", "0.6 秒"])
        state.highlights.automatic = false
        state.highlights.color = .purple
        state.highlights.duration = 1.2
        await Task.yield()
        XCTAssertEqual(try checkedTitles(), ["紫色", "1.2 秒"])
        XCTAssertTrue(state.highlights.shouldHighlight(.locate))
        XCTAssertEqual(PointerMenuState().highlights, HighlightPreferences())
    }

    @MainActor
    func testSingleConflictStaysVisibleAfterAnotherAction() async {
        let state = PointerMenuState()
        var statuses = Dictionary(uniqueKeysWithValues: PointerAction.defaults.map { ($0, OSStatus(0)) })
        statuses[.jump(2)] = -9878
        state.showRegistration(statuses)
        XCTAssertEqual(state.status, "快捷键已就绪 4/5")
        state.status = PointerAction.locate.message(for: PointerResult(point: .zero))
        XCTAssertEqual(state.shortcuts.count, 5)
        XCTAssertEqual(state.shortcuts.filter { $0.contains("注册失败") },
                       ["⌃⌘2　跳到 2 号屏中央 · 注册失败（-9878）"])
        statuses[.jump(2)] = 0
        state.showRegistration(statuses)
        XCTAssertEqual(state.status, "快捷键已就绪 5/5")
        XCTAssertFalse(state.shortcuts.contains { $0.contains("注册失败") })
    }

    @MainActor
    func testMenuRefreshesAfterLaunchDisconnectAndReconnect() async throws {
        guard #available(macOS 14.4, *) else {
            throw XCTSkip("NSHostingMenu is available on macOS 14.4 and later")
        }
        let state = PointerMenuState()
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
            state.screenRows = layout.menuRows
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
