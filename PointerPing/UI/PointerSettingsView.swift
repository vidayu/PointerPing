import SwiftUI

struct PointerSettingsView: View {
    @ObservedObject var state: PointerModel
    @ObservedObject var login: LoginItem
    @State private var tab = Tab.displays

    private enum Tab { case displays, shortcuts, general }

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
        .frame(width: 540, height: tab == .general ? 500 : 400)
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
                    if layout.bindings.entries.count > 1 {
                        Text("拖到另一行可互换屏幕编号。快捷键跟随编号，离线屏幕保留编号。")
                    }
                }
            } else {
                Text(state.displayStatus).foregroundStyle(.secondary)
            }
        }
    }

    private var shortcuts: some View {
        Form {
            Section {
                ForEach(PointerAction.defaults, id: \.self) { action in
                    let recording = state.recording == action
                    let title = action.title(for: state.jumpDestination)
                    HStack {
                        Text(title)
                        Spacer()
                        if let code = state.registration[action], code != 0 {
                            Label("注册失败", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption).foregroundStyle(.orange)
                                .help("系统拒绝了该组合（\(code)），请录制其他快捷键。")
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
                    }
                }
            } header: {
                Text(state.isPaused ? "全局快捷键已暂停" : "全局快捷键")
            } footer: {
                if let error = state.shortcutError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else if state.recording != nil {
                    Text("按下新组合键即可保存，按 Esc 取消。录制期间不会移动指针。")
                } else {
                    Text("点击快捷键进行录制。使用 ⌃、⌥ 或 ⌘ 与其他键组合，也可单独使用功能键。")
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
                Picker("持续时间", selection: $state.highlights.duration) {
                    ForEach(HighlightPreferences.durations, id: \.self) { duration in
                        Text(verbatim: "\(duration) 秒").tag(duration)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("指针高亮")
            } footer: {
                Text("关闭自动高亮后，按 \(state.shortcut(for: .locate)) 仍能原地定位。")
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
