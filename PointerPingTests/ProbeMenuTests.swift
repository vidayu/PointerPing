import SwiftUI
import XCTest

final class ProbeMenuTests: XCTestCase {
    @MainActor
    func testMenuRefreshesAfterLaunchDisconnectAndReconnect() async throws {
        guard #available(macOS 14.4, *) else {
            throw XCTSkip("NSHostingMenu is available on macOS 14.4 and later")
        }
        let state = ProbeMenuState()
        let menu = NSHostingMenu(rootView: ProbeMenu(state: state))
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
