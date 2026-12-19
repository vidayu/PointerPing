import SwiftUI

struct PointerSettingsView: View {
    @ObservedObject var state: PointerModel
    @ObservedObject var login: LoginItem
    @State private var tab = Tab.displays
    @State private var confirmingShortcutReset = false

    private enum Tab { case displays, shortcuts, general }

    private var contentHeight: CGFloat {
        switch tab {
        case .displays: 400
        case .shortcuts, .general: 500
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $tab) {
                displays
                    .tabItem { Label("屏幕", systemImage: "display.2") }.tag(Tab.displays)
                shortcuts
                    .tabItem { Label("快捷键", systemImage: "keyboard") }.tag(Tab.shortcuts)
                general
                    .tabItem { Label("通用", systemImage: "gearshape") }.tag(Tab.general)
            }
            if let error = state.storageError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout).padding(.bottom, 12)
            }
        }
        .frame(width: 540, height: contentHeight)
        .formStyle(.grouped)
        .background(ShortcutCapture(state: state))
        .onChange(of: tab) { _, _ in state.cancelRecording() }
        .onAppear { login.refresh() }
        .onDisappear { state.cancelRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if state.recording != nil { state.cancelRecording() }
        }
    }

    private var displays: some View {
        Form {
            if let layout = state.layout {
                Section {
                    DisplaySwapList(state: state, layout: layout)
                    if layout.onlineNumbers.count < layout.displays.count {
                        Label("部分屏幕身份不明，暂缓分配新编号。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("屏幕编号")
                } footer: {
                    if layout.bindings.entries.contains(where: layout.canRemove) {
                        Text("拖动可互换编号，快捷键跟随编号。移到离线屏幕行可见垃圾桶，也可右键移除。")
                    } else if layout.bindings.entries.count > 1 {
                        Text("拖到另一行可互换屏幕编号。快捷键跟随编号，离线屏幕保留编号。")
                    }
                    if layout.bindings.entries.contains(where: { state.shortcutCombo(for: .jump($0.number)) == nil }) {
                        Text("可在「快捷键」中为未分配的屏幕录制快捷键。")
                    }
                }
            } else {
                Text(state.displayStatus).foregroundStyle(.secondary)
            }
        }
    }

    private var shortcuts: some View {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                Form {
                    Section {
                        ForEach(orderedShortcuts, id: \.self) { action in
                            shortcutRow(action).id(action)
                        }
                    } header: {
                        Text(state.isPaused ? "全局快捷键已暂停" : "全局快捷键")
                    }
                }
                .onChange(of: state.recording) { _, action in
                    if let action { reader.scrollTo(action) }
                }
            }
            // Keep recording guidance and errors visible even when the list scrolls.
            HStack(spacing: 12) {
                Group {
                    if let error = state.shortcutError {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    } else if state.recording != nil {
                        Text("按下新组合键即可保存，按 Esc 取消。录制期间不会移动指针。")
                    } else {
                        Text("点按录制快捷键。可使用 ⌃、⌥ 或 ⌘ 组合键，也可单按功能键。")
                    }
                }
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)

                Button("全部恢复默认…") {
                    state.cancelRecording()
                    confirmingShortcutReset = true
                }
                .buttonStyle(.bordered)
                .fixedSize()
                .disabled(!state.hasCustomShortcuts)
            }
            .padding(.horizontal, 20).padding(.bottom, 10)
        }
        .alert("恢复所有默认快捷键？", isPresented: $confirmingShortcutReset) {
            Button("全部恢复默认", role: .destructive) { _ = state.restoreDefaultShortcuts() }
            Button("取消", role: .cancel) {}
        } message: {
            let locate = PointerAction.locate.defaultCombo?.label ?? "未分配"
            Text("将清除所有自定义快捷键。「找到鼠标」恢复为 \(locate)，10 号及以上屏幕恢复为「未分配」。屏幕编号和其他设置保持不变。")
        }
    }

    private var orderedShortcuts: [PointerAction] {
        [.locate, .goBack] + state.shortcutActions.filter { $0 != .locate && $0 != .goBack }
    }

    private func shortcutRow(_ action: PointerAction) -> some View {
        let recording = state.recording == action
        let title = action.title(for: state.jumpDestination)
        let code = state.registration[action] ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                if state.canRestoreShortcut(action) {
                    let target = action.defaultCombo?.label ?? "未分配"
                    Button("恢复为 \(target)") { state.restoreDefaultShortcut(action) }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .accessibilityLabel("\(title)，恢复为 \(target)")
                }
                Button {
                    if recording { state.cancelRecording() } else { state.record(action) }
                } label: {
                    Text(verbatim: recording ? "请按组合键…" : state.shortcut(for: action))
                        .monospacedDigit().frame(minWidth: 108)
                        .foregroundStyle(recording ? Color.accentColor : Color.primary)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("\(title)，\(recording ? "取消录制" : "录制快捷键")")
                .accessibilityValue(state.shortcut(for: action))
            }
            if state.shortcutCombo(for: action) == nil, let suggested = action.defaultCombo {
                Label("\(suggested.label) 不可用，可点按「未分配」录制其他快捷键。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            } else if code != 0 {
                Label("注册失败，可录制其他快捷键，或暂停后恢复快捷键重试。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .help("系统拒绝了该组合（\(code)）。")
            }
            if action == .locate {
                Text("轻按找鼠标，按住持续显示，松开收起。标记停在按下时的位置，最长 \(LocateTiming.limitSeconds) 秒。")
                    .font(.caption).foregroundStyle(.secondary)
                if state.shortcutCombo(for: action) == .legacyLocate, let target = action.defaultCombo {
                    Text("已保留旧版快捷键。点按「恢复为 \(target.label)」可换用左手组合。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var general: some View {
        Form {
            Section {
                Picker("跳转落点", selection: $state.jumpDestination) {
                    Text("屏幕中心").tag(JumpDestination.center)
                    Text("上次离开的位置").tag(JumpDestination.lastPosition)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(state.jumpDestination == .lastPosition
                     ? "只记住用快捷键跳离时的位置。退出应用或切回居中后清空。"
                     : "选择「上次离开的位置」后，用快捷键跳屏会记住各屏的指针位置。")
            }
            Section {
                Toggle("跳屏和返回时自动高亮", isOn: $state.highlights.automatic)
                LabeledContent("定位效果") {
                    HStack(spacing: 12) {
                        Picker("定位效果", selection: $state.highlights.style) {
                            ForEach(HighlightStyle.allCases, id: \.self) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                        Button("预览", systemImage: "play.fill") { state.trigger(.locate) }
                            .buttonStyle(.bordered)
                            .help("在当前指针位置预览高亮效果")
                    }
                }
                LabeledContent("高亮颜色") {
                    HighlightColorOptions(selection: $state.highlights.color)
                }
                Picker("短按与跳屏时长", selection: $state.highlights.duration) {
                    ForEach(HighlightPace.allCases, id: \.self) { pace in
                        Text(pace.title).tag(pace.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("指针高亮")
            } footer: {
                let landing = state.highlights.timing(for: .landing).duration
                let locate = state.highlights.timing(for: .locate).duration
                if state.highlights.automatic {
                    Text("跳屏与返回 \(landing, specifier: "%.1f") 秒，短按定位与预览 \(locate, specifier: "%.1f") 秒。")
                } else if !state.isPaused, state.registration[.locate] == 0 {
                    Text("短按 \(state.shortcut(for: .locate)) 仍可找到鼠标。短按定位与预览 \(locate, specifier: "%.1f") 秒。")
                } else {
                    Text("仍可从菜单找到鼠标。单次定位与预览 \(locate, specifier: "%.1f") 秒。")
                }
            }
            Section {
                Toggle("登录时启动 PointerPing", isOn: Binding(
                    get: { login.enabled }, set: { login.setEnabled($0) }
                ))
                .disabled(login.isBusy || login.requiresApproval)
                if login.requiresApproval {
                    HStack {
                        Button("打开系统设置") { login.openLoginItemsSettings() }
                        Spacer()
                        Button("取消申请") { login.setEnabled(false) }.disabled(login.isBusy)
                    }
                }
            } header: {
                Text("登录项")
            } footer: {
                Text(login.statusText)
            }
        }
        .toggleStyle(.switch)
    }
}

// Native popup menus can tint template symbols. Draw the highlight colors directly.
struct HighlightColorOptions: View {
    @Binding var selection: HighlightColor

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: selection.rawValue).foregroundStyle(.secondary)
            ForEach(HighlightColor.allCases, id: \.self) { color in
                let selected = selection == color
                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(Color(nsColor: color.nsColor))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.18), radius: 0.5, y: 0.5)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(selected ? 3 : 4)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(color.rawValue)
                .accessibilityLabel(color.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
