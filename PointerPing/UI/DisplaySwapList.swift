import Carbon.HIToolbox
import SwiftUI

private struct DragPreview: Equatable {
    let source: Int
    let target: Int?
    let translation: CGFloat
}

struct DisplaySwapList: View {
    @ObservedObject var state: PointerModel
    let layout: DisplayLayout
    @State private var drag: DragPreview?
    private let rowHeight: CGFloat = 56

    private var entries: [DisplayBindings.Entry] { layout.bindings.entries }

    var body: some View {
        VStack(spacing: 0) {
            // Slots and shortcuts stay put. Only the display identities change.
            ForEach(Array(entries.enumerated()), id: \.element.number) { index, entry in
                row(for: entry, index: index)
                    .overlay(alignment: .top) {
                        if index > 0 { Divider().padding(.horizontal, 6) }
                    }
                    .zIndex(drag?.source == index ? 1 : 0)
            }
        }
        .overlay {
            if entries.count > 1 {
                DisplayDragArea(layout: layout, preview: $drag) { source, target in
                    guard state.layout == layout else { return }
                    state.swapNumbers(source, target)
                }
            }
        }
        .onChange(of: layout) { _, _ in drag = nil }
    }

    private func row(for entry: DisplayBindings.Entry, index: Int) -> some View {
        let screen = try? layout.display(for: entry.uuid)
        let number = entry.number
        let shortcut = state.shortcut(for: .jump(number))
        let status = statusText(for: entry, screen: screen)
        let held = drag?.source == index
        return HStack(spacing: 12) {
            NumberedDisplay(number: number, online: screen != nil)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: entry.name).lineLimit(1)
                Text(verbatim: status).monospacedDigit().font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .background {
                if held {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .padding(.horizontal, -6)
                        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                }
            }
            .offset(y: offset(for: index))
            Text(verbatim: shortcut).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            if entries.count > 1 { grip }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .frame(height: rowHeight)
        .background {
            if drag?.target == index {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.accentColor.opacity(0.1))
                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(number) 号屏，\(entry.name)，\(status)，\(shortcut)")
        .accessibilityActions {
            ForEach(entries, id: \.number) { other in
                if number != other.number {
                    Button("与 \(other.number) 号屏 \(other.name) 互换") {
                        state.swapNumbers(number, other.number)
                    }
                }
            }
        }
    }

    private func offset(for index: Int) -> CGFloat {
        guard let drag else { return 0 }
        if index == drag.source { return drag.translation }
        if index == drag.target { return CGFloat(drag.source - index) * rowHeight }
        return 0
    }

    private var grip: some View {
        HStack(spacing: 3) {
            ForEach(0..<2) { _ in
                VStack(spacing: 3) {
                    ForEach(0..<3) { _ in Circle().frame(width: 2.5, height: 2.5) }
                }
            }
        }
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 2)
    }

    private func statusText(for entry: DisplayBindings.Entry, screen: DisplaySnapshot?) -> String {
        if let size = screen?.bounds.size {
            return "在线 · \(Int(size.width)) × \(Int(size.height))"
        }
        return layout.displays.contains { $0.uuid == entry.uuid } ? "身份冲突" : "离线"
    }
}

// Only the list handles this gesture. Nothing is exported to the system pasteboard.
private struct DisplayDragArea: NSViewRepresentable {
    let layout: DisplayLayout
    @Binding var preview: DragPreview?
    let swap: (Int, Int) -> Void

    func makeNSView(context: Context) -> DisplayDragView { DisplayDragView() }

    func updateNSView(_ view: DisplayDragView, context: Context) {
        view.layoutSnapshot = layout
        view.showPreview = { preview = $0 }
        view.swap = swap
    }
}

final class DisplayDragView: NSView {
    fileprivate var layoutSnapshot: DisplayLayout?
    fileprivate var showPreview: (DragPreview?) -> Void = { _ in }
    fileprivate var swap: (Int, Int) -> Void = { _, _ in }
    private var start: (point: CGPoint, index: Int, layout: DisplayLayout)?
    private var dragging = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(cancelOperation(_:)),
                               name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds.intersection(visibleRect), cursor: dragging ? .closedHand : .openHand)
    }

    private func row(at point: CGPoint, count: Int) -> Int? {
        guard count > 1, bounds.height > 0, bounds.contains(point), visibleRect.contains(point) else { return nil }
        let index = Int((point.y - bounds.minY) / bounds.height * CGFloat(count))
        return (0..<count).contains(index) ? index : nil
    }

    override func mouseDown(with event: NSEvent) {
        cancelOperation(nil)
        let point = convert(event.locationInWindow, from: nil)
        guard let layoutSnapshot,
              let index = row(at: point, count: layoutSnapshot.bindings.entries.count) else { return }
        window?.makeFirstResponder(self)
        start = (point, index, layoutSnapshot)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, start.layout == layoutSnapshot else { cancelOperation(nil); return }
        let count = start.layout.bindings.entries.count
        let point = convert(event.locationInWindow, from: nil)
        let dy = point.y - start.point.y
        guard dragging || abs(dy) >= 3 else { return }
        if !dragging {
            dragging = true
            window?.invalidateCursorRects(for: self)
        }
        let destination = row(at: point, count: count)
        let step = bounds.height / CGFloat(count)
        let y = min(max(dy, -CGFloat(start.index) * step), CGFloat(count - 1 - start.index) * step)
        showPreview(DragPreview(source: start.index, target: destination == start.index ? nil : destination,
                                translation: y))
        if !visibleRect.contains(point) { autoscroll(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        let origin = start
        let wasDragging = dragging
        cancelOperation(nil)
        guard wasDragging, let origin, origin.layout == layoutSnapshot else { return }
        let entries = origin.layout.bindings.entries
        let point = convert(event.locationInWindow, from: nil)
        guard let target = row(at: point, count: entries.count), target != origin.index else { return }
        swap(entries[origin.index].number, entries[target].number)
    }

    override func cancelOperation(_ sender: Any?) {
        start = nil
        if dragging {
            dragging = false
            showPreview(nil)
            window?.invalidateCursorRects(for: self)
        }
    }

    override func keyDown(with event: NSEvent) {
        if start != nil && event.keyCode == kVK_Escape { cancelOperation(nil) }
        else { super.keyDown(with: event) }
    }

    override func resignFirstResponder() -> Bool {
        cancelOperation(nil)
        return super.resignFirstResponder()
    }
}

private struct NumberedDisplay: View {
    let number: Int
    let online: Bool

    var body: some View {
        let tint = online ? Color.accentColor : Color.secondary
        VStack(spacing: 0) {
            Text(verbatim: String(number))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
                .padding(.horizontal, 3)
                .frame(width: 31, height: 21)
                .background {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(tint.opacity(0.1))
                        .strokeBorder(tint, lineWidth: 1.5)
                }
            Rectangle().frame(width: 3, height: 2)
            Capsule().frame(width: 12, height: 1.5)
        }
        .foregroundStyle(tint)
    }
}
