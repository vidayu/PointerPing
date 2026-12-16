import SwiftUI
import OSLog

@main
struct PointerPingApp: App {
    @NSApplicationDelegateAdaptor(AppController.self) private var controller

    var body: some Scene {
        MenuBarExtra("PointerPing", systemImage: "cursorarrow.rays") {
            PointerMenu(state: controller.state)
        }
        Settings {
            PointerSettingsView(state: controller.state, login: controller.login)
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    let state = PointerModel()
    let login = LoginItem()
    private let store = DisplayBindingStore(defaults: .standard)
    private var refreshTask: Task<Void, Never>?
    private var actions = PointerActions()
    private lazy var feedbackPanel = FeedbackPanel()
    private let log = Logger(subsystem: "com.vidayu.PointerPing", category: "Actions")
    private var attempts = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
        _ = refresh()
        state.start { [weak self] action in self?.handle(action) }
        log.notice("\(self.state.status, privacy: .public)")
        for (action, status) in state.registration where status != 0 {
            log.error("Registration failed: \(action.title, privacy: .public), \(status)")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTask?.cancel()
        feedbackPanel.dismiss()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        state.stop()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        login.refresh()
    }

    func applicationDidResignActive(_ notification: Notification) {
        state.cancelRecording()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        feedbackPanel.dismiss()
        scheduleRefresh()
    }

    @objc private func willSleep(_ notification: Notification) {
        feedbackPanel.dismiss()
        state.resetInput()
        refreshTask?.cancel()
        refreshTask = nil
    }

    @objc private func didWake(_ notification: Notification) {
        state.resetInput()
        login.refresh()
        scheduleRefresh()
    }

    private func scheduleRefresh(retries: Int = 3) {
        refreshTask?.cancel()
        state.displayStatus = "正在更新屏幕布局…"
        state.layout = nil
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
                state.displayStatus = "无法确认屏幕布局，请稍后重试"
                state.layout = nil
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
            if state.layout != layout {
                state.layout = layout
                let slots = layout.onlineNumbers.map(String.init).joined(separator: ",")
                log.notice("Displays: \(system.screens.count, privacy: .public), saved bindings: \(saved.entries.count, privacy: .public), online: \(slots, privacy: .public)")
            }
            return layout
        } catch {
            state.displayStatus = "无法读写屏幕绑定，已保留原数据"
            state.layout = nil
            log.error("Display bindings unavailable")
            return nil
        }
    }

    private func handle(_ action: PointerAction) {
        attempts += 1
        let inBackground = !NSApp.isActive
        // Locating needs no display bindings. A move always uses a fresh, stable layout.
        // After wake the first shortcut can arrive before the deferred refresh.
        // SystemDisplays.read validates the current AppKit and Quartz bounds together.
        let needsLayout = action != .locate
        let layout = needsLayout ? refresh(retries: 0) : nil
        let coordinates = layout?.coordinates
            ?? DisplayCoordinates(primaryHeight: NSScreen.screens.first?.frame.height ?? 0)
        var lastRead: CGPoint?
        let result = actions.perform(action, in: layout, read: {
            let position = NSEvent.mouseLocation
            lastRead = position
            return coordinates.quartzPoint(fromAppKit: position)
        }, move: { point in
            CGWarpMouseCursorPosition(point) == .success
        })
        let feedback = PointerFeedback(action: action, result: result, coordinates: coordinates,
                                       preferences: state.highlights)
        feedbackPanel.present(feedback, pointer: lastRead)
        let message = action.message(for: result)
        state.status = "第 \(attempts) 次 · \(state.shortcut(for: action)) · \(message)"
        // Report only the result, never cursor coordinates or other app identities.
        log.notice("第 \(self.attempts) 次 · \(message, privacy: .public), background: \(inBackground), activated: \(NSApp.isActive)")
    }
}
