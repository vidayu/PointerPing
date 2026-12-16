import SwiftUI

@MainActor
final class ProbeMenuState: ObservableObject {
    @Published var screenRows = ["正在识别显示器…"]
    @Published var status = "正在注册快捷键…"
}

// The menu is created before launch finishes. Observe updates in its content view.
struct ProbeMenu: View {
    @ObservedObject var state: ProbeMenuState

    var body: some View {
        Text("PointerPing · 阶段 2")
        Text("⌃⌘3　跳到 3 号屏中央")
        Divider()
        ForEach(state.screenRows, id: \.self) { row in Text(verbatim: row) }
        Divider()
        Text(verbatim: state.status)
        Divider()
        Button("退出 PointerPing") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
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
