import SwiftUI

struct PointerMenu: View {
    @ObservedObject var state: PointerModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("PointerPing")
        ForEach(PointerAction.defaults, id: \.self) { action in
            Text(verbatim: state.menuLabel(for: action))
        }
        Divider()
        ForEach(state.screenRows, id: \.self) { row in Text(verbatim: row) }
        Divider()
        Text(verbatim: state.status)
        if let error = state.storageError { Text(verbatim: error) }
        Divider()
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
}

extension PointerModel {
    func menuLabel(for action: PointerAction) -> String {
        let label = "\(shortcut(for: action))　\(action.title)"
        if isPaused { return label }
        guard let code = registration[action] else { return "\(label) · 未注册" }
        return code == 0 ? label : "\(label) · 注册失败（\(code)）"
    }
}

extension PointerAction {
    var title: String {
        switch self {
        case .jump(let number): "跳到 \(number) 号屏中央"
        case .locate: "原地定位"
        case .goBack: "返回上次跳转起点"
        }
    }

    func message(for result: PointerResult) -> String {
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
            return result.moved ? "已到达 \(number) 号屏中心" : "已在 \(number) 号屏中心"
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

    var menuRows: [String] {
        var rows = bindings.entries.map { entry in
            let label = "\(entry.number) 号 · \(entry.name)"
            do {
                let screen = try display(for: entry.uuid)
                let size = screen.bounds.size
                return "\(label) · 在线 · \(Int(size.width)) × \(Int(size.height))"
            } catch DisplayLayoutError.offline {
                return "\(label) · 离线"
            } catch {
                return "\(label) · 身份冲突"
            }
        }
        let unmatched = displays.count - onlineNumbers.count
        if unmatched > 0 {
            rows.append("屏幕身份不完整，暂缓分配新编号")
        } else if bindings.entries.count > displays.count {
            rows.append("离线屏保留编号，换接口后请核对")
        }
        return rows
    }
}
