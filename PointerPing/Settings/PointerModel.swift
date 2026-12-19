import AppKit
import Combine

@MainActor
final class PointerModel: ObservableObject {
    @Published var layout: DisplayLayout? {
        didSet {
            // A nil layout is transient during wake and display reconfiguration.
            guard let layout else { return }
            let available = PointerAction.shortcutActions(for: layout.bindings)
            guard available != shortcutActions else { return }
            shortcutActions = available
            if let recording, !available.contains(recording) { cancelRecording() }
            syncRegistrations()
        }
    }
    @Published var displayStatus = "正在识别显示器…"
    @Published private var actions = PointerActions()
    @Published private(set) var preferences: Preferences
    @Published private(set) var shortcutActions = PointerAction.defaults
    @Published private(set) var registration: [PointerAction: OSStatus] = [:]
    @Published private(set) var isPaused = false
    @Published private(set) var pauseWarning: String?
    @Published private(set) var recording: PointerAction?
    @Published private(set) var shortcutError: String?
    @Published private(set) var storageError: String?

    private let hotKeys: GlobalHotKeys
    private let store: PreferenceStore
    private let displays: DisplayBindingStore
    private let currentScreens: @MainActor () -> [DisplaySnapshot]?
    private var onAction: ((PointerAction, ActionSource) -> Void)?
    private var onLocateRelease: (() -> Void)?
    private var onLocateCancel: (() -> Void)?
    private var locatePressed = false

    init(defaults: UserDefaults = .standard, hotKeys: GlobalHotKeys = GlobalHotKeys(),
         currentScreens: @escaping @MainActor () -> [DisplaySnapshot]? = { SystemDisplays.read()?.screens }) {
        self.hotKeys = hotKeys
        self.currentScreens = currentScreens
        store = PreferenceStore(defaults: defaults)
        displays = DisplayBindingStore(defaults: defaults)
        let saved = try? displays.load()
        if let saved {
            shortcutActions = PointerAction.shortcutActions(for: saved)
        }
        do {
            preferences = try store.load(persistInitial: true)
            if saved == nil {
                storageError = "无法读取屏幕绑定，已保留原数据。"
            }
        } catch {
            preferences = .legacy
            storageError = "无法读写偏好，暂用旧版默认值。修改设置后将保存新的偏好。"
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

    // A user can explicitly replace an unreadable record. If a different copy
    // has since repaired it or changed a shortcut, keep that newer record.
    private var preferencesChangedOnDisk: Bool {
        guard let latest = try? store.load() else { return false }
        return latest != preferences
    }

    private func save(_ updated: Preferences, failure: String) {
        guard !preferencesChangedOnDisk else {
            storageError = "偏好已变化，请重新打开 PointerPing 后再试。"
            return
        }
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
        locatePressed = false
        onAction?(action, .interface)
    }

    // Derive extra digit shortcuts from known numbers. Only user edits are persisted,
    // so a conflicting default never replaces an existing shortcut or changes preferences.
    private func candidate(for action: PointerAction) -> KeyCombo? {
        if let saved = preferences.shortcuts[action] { return saved }
        guard let combo = action.defaultCombo, !preferences.shortcuts.values.contains(combo) else { return nil }
        return combo
    }

    func shortcutCombo(for action: PointerAction) -> KeyCombo? {
        guard shortcutActions.contains(action) else { return nil }
        if preferences.shortcuts[action] == nil, let status = registration[action], status != 0 {
            return nil
        }
        return candidate(for: action)
    }

    func shortcut(for action: PointerAction) -> String {
        shortcutCombo(for: action)?.label ?? "未分配"
    }

    var hasCustomShortcuts: Bool {
        preferences.shortcuts.contains { $0.key.defaultCombo != $0.value }
    }

    func canRestoreShortcut(_ action: PointerAction) -> Bool {
        shortcutActions.contains(action) && shortcutCombo(for: action) != action.defaultCombo
    }

    // A saved shortcut still belongs to its action if registration failed or its display is offline.
    private func canAssign(_ combo: KeyCombo, to action: PointerAction) -> Bool {
        let owner = preferences.shortcuts.first { $0.key != action && $0.value == combo }?.key
            ?? shortcutActions.first { $0 != action && shortcutCombo(for: $0) == combo }
        guard let owner else { return true }
        shortcutError = "\(combo.label) 已用于“\(owner.title(for: jumpDestination))”，原快捷键未变。"
        return false
    }

    @discardableResult
    func restoreDefaultShortcut(_ action: PointerAction) -> Bool {
        guard canRestoreShortcut(action) else { return false }
        cancelLocate()
        cancelRecording()
        let target = action.defaultCombo
        if let target, !canAssign(target, to: action) { return false }
        var updated = preferences
        // Only the original five bindings are stored. Extra digits are automatic again.
        updated.shortcuts[action] = PointerAction.defaults.contains(action) ? target : nil
        return restore(updated, changes: [(action, target)])
    }

    @discardableResult
    func restoreDefaultShortcuts() -> Bool {
        guard hasCustomShortcuts else { return false }
        cancelLocate()
        cancelRecording()
        var updated = preferences
        updated.shortcuts = Preferences().shortcuts
        // A custom combination can also block another screen's automatic digit.
        // Leave unaffected keys alone, including any pre-existing OS conflicts.
        let changes = shortcutActions.filter { candidate(for: $0) != $0.defaultCombo }
            .map { (action: $0, combo: $0.defaultCombo) }
        return restore(updated, changes: changes)
    }

    private func restore(_ updated: Preferences, changes: [(action: PointerAction, combo: KeyCombo?)]) -> Bool {
        let active = onAction != nil && !isPaused
        do {
            guard try store.load() == preferences else {
                shortcutError = "偏好已变化，请重新打开 PointerPing 后再试。"
                return false
            }
            try store.save(updated) {
                if active {
                    try hotKeys.replaceBatch(changes)
                } else if isPaused {
                    for (_, combo) in changes {
                        if let combo, probeWhilePaused(combo) != 0 {
                            throw GlobalHotKeys.BatchFailure(combo: combo)
                        }
                    }
                }
            }
            preferences = updated
            var statuses = registration
            for (action, combo) in changes {
                statuses[action] = active && combo != nil ? 0 : nil
            }
            registration = statuses
            // A single reset can free a different display's automatic digit.
            syncRegistrations()
            storageError = nil
            return true
        } catch let failure as GlobalHotKeys.BatchFailure {
            if failure.rollbackFailures.isEmpty {
                shortcutError = "系统无法切换 \(failure.combo.label)，已保留原快捷键。"
            } else {
                registration.merge(failure.rollbackFailures) { _, code in code }
                shortcutError = "已保留原设置，部分快捷键注册失败。请暂停后恢复快捷键。"
            }
        } catch {
            shortcutError = "无法保存默认快捷键，已保留原设置。"
        }
        return false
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

    @discardableResult
    func removeOfflineDisplay(_ entry: DisplayBindings.Entry) -> Bool {
        // The panel can be confirmed before the system's display-change notification arrives.
        guard let layout, layout.canRemove(entry),
              let live = currentScreens(), let online = DisplayBindings.identities(in: live),
              online == DisplayBindings.identities(in: layout.displays) else {
            storageError = "屏幕状态已变化或无法确认离线，未移除屏幕。"
            return false
        }
        let action = PointerAction.jump(entry.number)
        let isExtra = !PointerAction.defaults.contains(action)
        var bindings = layout.bindings
        bindings.remove(entry)
        var updated = preferences
        if isExtra { updated.shortcuts[action] = nil }

        do {
            guard try displays.load() == layout.bindings, try store.load() == preferences else {
                storageError = "屏幕编号或快捷键已变化，请核对后重试。"
                return false
            }
            // Finish both encodes before releasing the key or writing either store.
            func saveBindings() throws {
                try displays.save(bindings) {
                    if isExtra && !hotKeys.remove(action, keepOnFailure: true) {
                        throw RemovalError.shortcutInUse
                    }
                }
            }
            if updated != preferences {
                try store.save(updated, after: saveBindings)
                preferences = updated
            } else {
                try saveBindings()
            }
        } catch RemovalError.shortcutInUse {
            storageError = "暂时无法释放快捷键，已保留屏幕和快捷键。请重试。"
            return false
        } catch {
            storageError = "无法保存更改，已保留屏幕和快捷键。"
            return false
        }

        actions.forgetDisplay(entry.uuid)
        self.layout = DisplayLayout(displays: layout.displays, bindings: bindings,
                                    primaryHeight: layout.primaryHeight)
        storageError = nil
        return true
    }

    private enum RemovalError: Error { case shortcutInUse }

    func start(onPress: @escaping (PointerAction, ActionSource) -> Void,
               onLocateRelease: (() -> Void)? = nil, onLocateCancel: (() -> Void)? = nil) {
        onAction = onPress
        self.onLocateRelease = onLocateRelease
        self.onLocateCancel = onLocateCancel
        register()
    }

    // Disassociate feedback without rearming a key the user is still holding.
    func cancelLocate() {
        locatePressed = false
        onLocateCancel?()
    }

    private func register() {
        var bindings: [PointerAction: KeyCombo] = [:]
        for action in shortcutActions { bindings[action] = candidate(for: action) }
        registration = hotKeys.start(bindings) { [weak self] action in
            guard let self, !isPaused else { return }
            // Carbon delivers an already registered combination instead of a local keyDown.
            if recording != nil {
                if let combo = shortcutCombo(for: action) { capture(combo) }
            } else {
                locatePressed = action == .locate
                onAction?(action, .shortcut)
            }
        } onRelease: { [weak self] action in
            guard let self, action == .locate, locatePressed else { return }
            locatePressed = false
            onLocateRelease?()
        }
    }

    // A display connection must not release existing keys or reset their held state.
    private func syncRegistrations() {
        for action in registration.keys where !shortcutActions.contains(action) {
            hotKeys.remove(action)
            registration[action] = nil
        }
        // A previously rejected digit may have been registered for a different
        // action since then. Drop its stale error so it can return when freed.
        for (action, code) in registration where code != 0 && candidate(for: action) == nil {
            registration[action] = nil
        }
        guard onAction != nil, !isPaused else { return }
        for action in shortcutActions where registration[action] == nil {
            guard let combo = candidate(for: action) else { continue }
            registration[action] = hotKeys.replace(action, with: combo)
        }
    }

    private func probeWhilePaused(_ combo: KeyCombo) -> OSStatus {
        let status = hotKeys.probe(combo)
        pauseWarning = hotKeys.hasPendingRemovals ? "部分按键未能释放，恢复时将重试" : nil
        return status
    }

    func togglePause() {
        cancelLocate()
        cancelRecording()
        isPaused.toggle()
        if isPaused {
            let released = hotKeys.stop()
            // A rejected automatic shortcut must stay unassigned until we retry on resume.
            registration = registration.filter { $0.value != 0 && preferences.shortcuts[$0.key] == nil }
            pauseWarning = released ? nil : "部分按键未能释放，恢复时将重试"
        } else {
            pauseWarning = nil
            register()
        }
    }

    func stop() {
        cancelLocate()
        cancelRecording()
        hotKeys.stop()
        onAction = nil
        onLocateRelease = nil
        onLocateCancel = nil
        actions = PointerActions()
    }

    func resetInput() {
        cancelLocate()
        cancelRecording()
        hotKeys.resetPressedKeys()
    }

    func record(_ action: PointerAction) {
        guard shortcutActions.contains(action) else { return }
        cancelLocate()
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
        guard canAssign(combo, to: action) else { return }
        guard !preferencesChangedOnDisk else {
            shortcutError = "偏好已变化，请重新打开 PointerPing 后再试。"
            return
        }
        var updated = preferences
        updated.shortcuts[action] = combo
        do {
            try store.save(updated) {
                let code = isPaused ? probeWhilePaused(combo) : hotKeys.replace(action, with: combo)
                guard code == 0 else { throw RegistrationFailure(code: code) }
            }
            preferences = updated
            registration[action] = isPaused ? nil : 0
            // Moving a custom shortcut may have freed another display's default key.
            syncRegistrations()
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
