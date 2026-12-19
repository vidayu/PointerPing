import SwiftUI

struct PointerMenu: View {
    @ObservedObject var state: PointerModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("PointerPing")
        Divider()
        if let layout = state.layout {
            ForEach(layout.bindings.entries, id: \.number) { entry in
                let screen = try? layout.display(for: entry.uuid)
                let name = screen?.isBuiltIn == true ? "内建显示器" : entry.name
                let issue = layout.displays.contains { $0.uuid == entry.uuid } ? "身份冲突" : "离线"
                command(.jump(entry.number), title: "跳到 \(entry.number) 号屏 · \(name)" +
                        (screen == nil ? "（\(issue)）" : ""), enabled: screen != nil)
            }
            if layout.onlineNumbers.count < layout.displays.count {
                Text("部分屏幕身份不明，请检查屏幕设置")
            }
        } else {
            Text(verbatim: state.displayStatus)
        }
        Divider()
        command(.locate)
        command(.goBack, enabled: state.hasReturnPoint)
        Divider()
        if let error = state.storageError { Text(verbatim: error) }
        if let warning = state.pauseWarning { Text(verbatim: warning) }
        Button("设置…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",", modifiers: .command)
        Button(state.isPaused ? "恢复快捷键" : "暂停快捷键") { state.togglePause() }
        Divider()
        Button("退出 PointerPing") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func command(_ action: PointerAction, title: String? = nil, enabled: Bool = true) -> some View {
        let title = title ?? action.title(for: state.jumpDestination)
        // Do not install a local equivalent when the global shortcut is unavailable.
        let combo = state.shortcutCombo(for: action)
        let registration = state.registration[action]
        let active = !state.isPaused && state.recording == nil && registration == 0
        let shortcut = active ? combo?.menuShortcut : nil
        let label: String
        if let combo, let registration, registration != 0 {
            label = "\(title)  ⚠︎ \(combo.label) 注册失败"
        } else if active, let combo, shortcut == nil {
            label = "\(title)  \(combo.label)"
        } else {
            label = title
        }
        return Button { state.trigger(action) } label: {
            Text(verbatim: label)
        }
        .keyboardShortcut(shortcut)
        .disabled(!enabled)
    }
}

extension PointerAction {
    func title(for jumpDestination: JumpDestination) -> String {
        switch self {
        case .jump(let number):
            jumpDestination == .center ? "跳到 \(number) 号屏中央" : "跳到 \(number) 号屏"
        case .locate: "找到鼠标"
        case .goBack: "返回上次位置"
        }
    }

    func message(for result: PointerResult, jumpDestination: JumpDestination = .center) -> String {
        if let error = result.failure {
            switch error {
            case .noReturnPoint: return "暂无可返回的位置"
            case .unassigned: return "目标屏幕尚未绑定"
            case .offline: return self == .goBack ? "原屏未连接，重连后可返回" : "目标屏幕未连接"
            case .unknownIdentity: return "无法确认屏幕身份，请核对屏幕列表"
            case .outOfBounds: return self == .goBack ? "原位置已超出屏幕范围" : "位置超出屏幕范围"
            case .moveFailed: return "指针移动失败"
            case .unconfirmed: return "未能确认指针位置"
            case .layoutUnavailable: return "屏幕布局未就绪，请稍后重试"
            }
        }
        switch self {
        case .jump(let number):
            let place = jumpDestination == .center ? "\(number) 号屏中心" : "\(number) 号屏"
            return result.moved ? "已到达 \(place)" : "已在 \(place)"
        case .locate: return "已在原地高亮指针"
        case .goBack: return "已返回上次跳转起点"
        }
    }
}

extension DisplayLayout {
    var onlineNumbers: [Int] {
        bindings.entries.compactMap { entry in
            (try? display(for: entry.uuid)) == nil ? nil : entry.number
        }
    }
}
