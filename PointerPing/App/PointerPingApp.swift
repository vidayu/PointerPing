import SwiftUI
import OSLog

@main
struct PointerPingApp: App {
    @NSApplicationDelegateAdaptor(ProbeController.self) private var controller

    var body: some Scene {
        MenuBarExtra("PointerPing", systemImage: "cursorarrow.rays") {
            ProbeMenu(state: controller.menu)
        }
    }
}

@MainActor
final class ProbeController: NSObject, NSApplicationDelegate {
    let menu = ProbeMenuState()
    private let store = DisplayBindingStore(defaults: .standard)
    private var refreshTask: Task<Void, Never>?
    private var lastLayout: DisplayLayout?
    private let hotKey = TestHotKey()
    private let probe = JumpProbe()
    private let log = Logger(subsystem: "com.vidayu.PointerPing", category: "Probe")
    private var attempts = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
        _ = refresh()
        let result = hotKey.start { [weak self] in self?.testJump() }
        menu.status = result == 0 ? "快捷键已就绪" : "快捷键注册失败（\(result)）"
        log.notice("Hotkey registration: \(result, privacy: .public)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTask?.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        hotKey.stop()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        scheduleRefresh()
    }

    @objc private func didWake(_ notification: Notification) {
        scheduleRefresh()
    }

    private func scheduleRefresh(retries: Int = 3) {
        refreshTask?.cancel()
        menu.screenRows = ["正在更新屏幕布局…"]
        refreshTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self else { return }
            refreshTask = nil
            _ = refresh(retries: retries)
        }
    }

    // A key press also takes a fresh snapshot, in case the notification hasn't arrived yet.
    private func refresh(retries: Int = 3) -> DisplayLayout? {
        guard let system = SystemDisplays.read() else {
            if retries > 0 {
                scheduleRefresh(retries: retries - 1)
            } else {
                menu.screenRows = ["无法确认屏幕布局，请稍后重试"]
            }
            return nil
        }
        do {
            let saved = try store.load()
            var bindings = saved
            if !bindings.reconcile(with: system.screens), retries > 0 {
                scheduleRefresh(retries: retries - 1)
                return nil
            }
            if saved != bindings { try store.save(bindings) }
            let layout = DisplayLayout(displays: system.screens, bindings: bindings,
                                       primaryHeight: system.primaryHeight)
            menu.screenRows = layout.menuRows
            if lastLayout != layout {
                let slots = layout.onlineNumbers.map(String.init).joined(separator: ",")
                log.notice("Displays: \(system.screens.count, privacy: .public), saved bindings: \(saved.entries.count, privacy: .public), online: \(slots, privacy: .public)")
            }
            lastLayout = layout
            return layout
        } catch {
            menu.screenRows = ["无法读写屏幕绑定，已保留原数据"]
            log.error("Display bindings unavailable")
            return nil
        }
    }

    private func testJump() {
        attempts += 1
        let inBackground = !NSApp.isActive
        let result: String
        if refreshTask == nil, let layout = refresh(retries: 0) {
            result = probe.run(in: layout)
        } else {
            result = "屏幕布局未就绪，未移动指针"
        }
        menu.status = "第 \(attempts) 次 · \(result)"
        // Report only the result, never cursor coordinates or other app identities.
        log.notice("\(self.menu.status, privacy: .public), background: \(inBackground), activated: \(NSApp.isActive)")
    }
}
