import AppKit
import Combine

@MainActor
final class PointerModel: ObservableObject {
    @Published var layout: DisplayLayout?
    @Published var displayStatus = "正在识别显示器…"
    @Published private var actions = PointerActions()
    @Published private(set) var preferences: Preferences
    @Published private(set) var registration: [PointerAction: OSStatus] = [:]
    @Published private(set) var isPaused = false
    @Published private(set) var pauseWarning: String?
    @Published private(set) var recording: PointerAction?
    @Published private(set) var shortcutError: String?
    @Published private(set) var storageError: String?

    private let hotKeys: GlobalHotKeys
    private let store: PreferenceStore
    private let displays: DisplayBindingStore
    private var onAction: ((PointerAction, ActionSource) -> Void)?

    init(defaults: UserDefaults = .standard, hotKeys: GlobalHotKeys = GlobalHotKeys()) {
        self.hotKeys = hotKeys
        store = PreferenceStore(defaults: defaults)
        displays = DisplayBindingStore(defaults: defaults)
        do {
            preferences = try store.load()
        } catch {
            preferences = Preferences()
            storageError = "无法读取偏好，暂用默认值。修改设置后将保存新的偏好。"
        }
    }

    var highlights: HighlightPreferences {
        get { preferences.highlights }
        set {
            var updated = preferences
            updated.highlights = newValue
            save(updated, failure: "高亮偏好保存失败，已保留原设置。")
        }
    }

    var jumpDestination: JumpDestination {
        get { preferences.jumpDestination }
        set {
            guard newValue != preferences.jumpDestination else { return }
            var updated = preferences
            updated.jumpDestination = newValue
            save(updated, failure: "跳转落点保存失败，已保留原设置。")
        }
    }

    private func save(_ updated: Preferences, failure: String) {
        do {
            try store.save(updated)
            if preferences.jumpDestination != updated.jumpDestination && updated.jumpDestination == .center {
                actions.clearDisplayMemory()
            }
            preferences = updated
            storageError = nil
        } catch {
            storageError = failure
        }
    }

    var hasReturnPoint: Bool { actions.returnPoint != nil }

    func perform(_ action: PointerAction, from source: ActionSource,
                 read: () -> CGPoint, move: (CGPoint) -> Bool) -> PointerResult {
        actions.perform(action, in: layout, source: source, jumpDestination: jumpDestination,
                        read: read, move: move)
    }

    func trigger(_ action: PointerAction) {
        // Pausing releases global bindings, but menu commands and previews remain available.
        if recording != nil { cancelRecording() }
        onAction?(action, .interface)
    }

    func shortcut(for action: PointerAction) -> String {
        preferences.shortcuts[action]?.label ?? "未分配"
    }

    @discardableResult
    func swapNumbers(_ first: Int, _ second: Int) -> Bool {
        guard let layout, first != second else { return false }
        var bindings = layout.bindings
        do {
            guard try displays.load() == bindings, bindings.swapNumbers(first, second) else {
                storageError = "屏幕编号已变化，请核对后重试。"
                return false
            }
            try displays.save(bindings)
            self.layout = DisplayLayout(displays: layout.displays, bindings: bindings,
                                        primaryHeight: layout.primaryHeight)
            storageError = nil
            return true
        } catch {
            storageError = "屏幕编号保存失败，已保留原绑定。"
            return false
        }
    }

    func start(onPress: @escaping (PointerAction, ActionSource) -> Void) {
        onAction = onPress
        register()
    }

    private func register() {
        registration = hotKeys.start(preferences.shortcuts) { [weak self] action in
            guard let self, !isPaused else { return }
            // Carbon delivers an already registered combination instead of a local keyDown.
            if recording != nil {
                if let combo = preferences.shortcuts[action] { capture(combo) }
            } else {
                onAction?(action, .shortcut)
            }
        }
    }

    func togglePause() {
        cancelRecording()
        isPaused.toggle()
        if isPaused {
            let released = hotKeys.stop()
            registration.removeAll()
            pauseWarning = released ? nil : "部分按键未能释放，恢复时将重试"
        } else {
            pauseWarning = nil
            register()
        }
    }

    func stop() {
        cancelRecording()
        hotKeys.stop()
        onAction = nil
        actions = PointerActions()
    }

    func resetInput() {
        cancelRecording()
        hotKeys.resetPressedKeys()
    }

    func record(_ action: PointerAction) {
        shortcutError = nil
        recording = action
    }

    func cancelRecording() {
        recording = nil
        shortcutError = nil
    }

    func capture(_ combo: KeyCombo) {
        guard let action = recording else { return }
        recording = nil
        if combo.isMenuShortcut {
            shortcutError = "\(combo.label) 已用于 PointerPing 菜单，原快捷键未变。"
            return
        }
        guard combo.isValid else {
            shortcutError = "请使用 ⌃、⌥ 或 ⌘ 加其他键，或使用功能键。"
            return
        }
        if let other = preferences.shortcuts.first(where: { $0.key != action && $0.value == combo }) {
            shortcutError = "\(combo.label) 已用于“\(other.key.title(for: jumpDestination))”，原快捷键未变。"
            return
        }
        var updated = preferences
        updated.shortcuts[action] = combo
        do {
            try store.save(updated) {
                let code = isPaused ? hotKeys.probe(combo) : hotKeys.replace(action, with: combo)
                guard code == 0 else { throw RegistrationFailure(code: code) }
            }
            preferences = updated
            if !isPaused { registration[action] = 0 }
            storageError = nil
        } catch let error as RegistrationFailure {
            shortcutError = "系统无法注册 \(combo.label)（\(error.code)），原快捷键未变。"
        } catch {
            shortcutError = "快捷键保存失败，原快捷键未变。"
        }
    }

    private struct RegistrationFailure: Error {
        let code: OSStatus
    }
}
