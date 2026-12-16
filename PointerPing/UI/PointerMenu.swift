import SwiftUI

@MainActor
final class PointerMenuState: ObservableObject {
    @Published var screenRows = ["正在识别显示器…"]
    @Published private(set) var shortcuts: [String] = []
    @Published var status = "正在注册快捷键…"
    @Published var highlights = HighlightPreferences()

    func showRegistration(_ results: [PointerAction: OSStatus]) {
        shortcuts = PointerAction.defaults.map { action in
            let label = "\(action.shortcut)　\(action.title)"
            guard let code = results[action] else { return "\(label) · 未注册" }
            return code == 0 ? label : "\(label) · 注册失败（\(code)）"
        }
        let count = PointerAction.defaults.filter { results[$0] == 0 }.count
        status = "快捷键已就绪 \(count)/\(PointerAction.defaults.count)"
    }
}

// The menu is created before launch finishes. Observe updates in its content view.
struct PointerMenu: View {
    @ObservedObject var state: PointerMenuState

    var body: some View {
        Text("PointerPing · 阶段 4")
        ForEach(state.shortcuts, id: \.self) { row in Text(verbatim: row) }
        Divider()
        ForEach(state.screenRows, id: \.self) { row in Text(verbatim: row) }
        Divider()
        Text(verbatim: state.status)
        Divider()
        Menu("光圈（仅本次运行）") {
            Toggle("跳屏和返回时自动高亮", isOn: $state.highlights.automatic)
            Divider()
            Picker("颜色", selection: $state.highlights.color) {
                ForEach(HighlightColor.allCases, id: \.self) { color in
                    Text(verbatim: color.rawValue).tag(color)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Picker("时长", selection: $state.highlights.duration) {
                ForEach(HighlightPreferences.durations, id: \.self) { seconds in
                    Text(verbatim: "\(seconds) 秒").tag(seconds)
                }
            }
            .pickerStyle(.inline)
        }
        Button("退出 PointerPing") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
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
