import Carbon.HIToolbox
import SwiftUI

private struct DragPreview: Equatable {
    let source: Int
    let target: Int?
    let translation: CGFloat
}

private enum DisplayRow {
    static let inset: CGFloat = 6
    static let spacing: CGFloat = 12
    static let gripWidth: CGFloat = 12
    static let buttonWidth: CGFloat = 28
}

// Let SwiftUI place the hit target beside the actual (possibly custom) shortcut.
private struct RemovalSlots: PreferenceKey {
    static var defaultValue: [Int: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct DisplaySwapList: View {
    @ObservedObject var state: PointerModel
    let layout: DisplayLayout
    @State private var drag: DragPreview?
    @State private var pendingRemoval: DisplayBindings.Entry?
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
        .overlayPreferenceValue(RemovalSlots.self) { slots in
            if entries.count > 1 || !slots.isEmpty {
                GeometryReader { proxy in
                    DisplayDragArea(layout: layout, buttonFrames: slots.mapValues { proxy[$0] },
                                    preview: $drag, requestRemoval: requestRemoval) { source, target in
                        guard state.layout == layout else { return }
                        state.swapNumbers(source, target)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
        .onChange(of: layout) { _, _ in
            drag = nil
            pendingRemoval = nil
        }
        .onDisappear { pendingRemoval = nil }
        .alert("移除离线屏幕？", isPresented: Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { entry in
            Button("移除", role: .destructive) { _ = state.removeOfflineDisplay(entry) }
            Button("取消", role: .cancel) {}
        } message: { entry in
            Text(verbatim: removalMessage(for: entry))
        }
    }

    private func requestRemoval(_ entry: DisplayBindings.Entry) {
        guard state.layout == layout, layout.canRemove(entry) else { return }
        pendingRemoval = entry
    }

    private func removalMessage(for entry: DisplayBindings.Entry) -> String {
        let action = PointerAction.jump(entry.number)
        var effect = "将释放编号"
        if let combo = state.shortcutCombo(for: action) {
            if PointerAction.defaults.contains(action) {
                effect += "，快捷键 \(combo.label) 仍用于该编号"
            } else {
                effect += "，并移除快捷键 \(combo.label)"
            }
        }
        return "移除 \(entry.number) 号屏「\(entry.name)」后，\(effect)。其他屏幕编号不变。\n\n这台显示器再次接入时，将按新屏幕分配编号。"
    }

    private func row(for entry: DisplayBindings.Entry, index: Int) -> some View {
        let screen = try? layout.display(for: entry.uuid)
        let number = entry.number
        let shortcut = state.shortcut(for: .jump(number))
        let status = statusText(for: entry, screen: screen)
        let held = drag?.source == index
        return HStack(spacing: DisplayRow.spacing) {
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
            if layout.canRemove(entry) {
                Color.clear
                    .frame(width: DisplayRow.buttonWidth, height: DisplayRow.buttonWidth)
                    .anchorPreference(key: RemovalSlots.self, value: .bounds) { [index: $0] }
            }
            Text(verbatim: shortcut).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            if entries.count > 1 { grip.frame(width: DisplayRow.gripWidth) }
        }
        .padding(.horizontal, DisplayRow.inset)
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
            if layout.canRemove(entry) {
                Button("移除离线屏幕…") { requestRemoval(entry) }
            }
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
    let buttonFrames: [Int: CGRect]
    @Binding var preview: DragPreview?
    let requestRemoval: (DisplayBindings.Entry) -> Void
    let swap: (Int, Int) -> Void

    func makeNSView(context: Context) -> DisplayDragView { DisplayDragView() }

    func updateNSView(_ view: DisplayDragView, context: Context) {
        view.updateLayout(layout, buttonFrames: buttonFrames)
        view.showPreview = { preview = $0 }
        view.requestRemoval = requestRemoval
        view.swap = swap
    }
}

private final class RemovalButton: NSButton {
    override func menu(for event: NSEvent) -> NSMenu? {
        superview?.menu(for: event)
    }

    func show(underPointer: Bool) {
        if isHidden {
            isHidden = false
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.duration = 0.12
                layer?.add(fade, forKey: "reveal")
            }
        }
        let tint: NSColor = underPointer ? .systemRed : .secondaryLabelColor
        guard contentTintColor != tint else { return }
        contentTintColor = tint
        layer?.backgroundColor = underPointer ? tint.withAlphaComponent(0.10).cgColor : nil
    }
}

final class DisplayDragView: NSView {
    private var layoutSnapshot: DisplayLayout?
    private var removalButtons: [Int: RemovalButton] = [:]
    private var hoveredButton: RemovalButton?
    private var hoverArea: NSTrackingArea?
    var requestRemoval: (DisplayBindings.Entry) -> Void = { _ in }
    fileprivate var showPreview: (DragPreview?) -> Void = { _ in }
    fileprivate var swap: (Int, Int) -> Void = { _, _ in }
    private var start: (point: CGPoint, index: Int, layout: DisplayLayout)?
    private var dragging = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The overlay owns mouse tracking. Native child buttons receive clicks before
    // the drag view without creating dead zones over the name or the grip.
    fileprivate func updateLayout(_ layout: DisplayLayout, buttonFrames: [Int: CGRect]) {
        if layout != layoutSnapshot { rebuildButtons(for: layout) }
        for (index, button) in removalButtons {
            button.frame = buttonFrames[index] ?? .zero
        }
    }

    private func rebuildButtons(for layout: DisplayLayout) {
        start = nil
        dragging = false
        layoutSnapshot = layout
        hoveredButton = nil
        for button in removalButtons.values { button.removeFromSuperview() }
        removalButtons.removeAll()
        for (index, entry) in layout.bindings.entries.enumerated() where layout.canRemove(entry) {
            let button = RemovalButton(title: "", target: self, action: #selector(removeClicked(_:)))
            button.isHidden = true
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
            button.symbolConfiguration = .init(pointSize: 14, weight: .regular)
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.tag = entry.number
            button.setAccessibilityLabel("移除离线的 \(entry.number) 号屏，\(entry.name)")
            button.toolTip = "移除离线屏幕…"
            addSubview(button)
            removalButtons[index] = button
        }
        if let hoverArea, removalButtons.isEmpty {
            removeTrackingArea(hoverArea)
            self.hoverArea = nil
        } else if hoverArea == nil, !removalButtons.isEmpty {
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow,
                                      .mouseEnteredAndExited, .mouseMoved], owner: self, userInfo: nil)
            addTrackingArea(area)
            hoverArea = area
        }
        window?.invalidateCursorRects(for: self)
    }

    @objc private func removeClicked(_ button: NSButton) {
        guard button.superview === self, !button.isHidden, !dragging, let layoutSnapshot,
              let entry = layoutSnapshot.bindings.entries.first(where: { $0.number == button.tag }),
              layoutSnapshot.canRemove(entry) else { return }
        requestRemoval(entry)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard !dragging, let layoutSnapshot,
              let index = row(at: point, count: layoutSnapshot.bindings.entries.count) else { return nil }
        let entry = layoutSnapshot.bindings.entries[index]
        guard layoutSnapshot.canRemove(entry) else { return nil }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "移除离线屏幕…", action: #selector(removeFromMenu(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        item.target = self
        item.representedObject = entry
        return menu
    }

    @objc private func removeFromMenu(_ item: NSMenuItem) {
        // A display can reconnect or change numbers while the menu is open.
        guard !dragging, let entry = item.representedObject as? DisplayBindings.Entry,
              layoutSnapshot?.canRemove(entry) == true else { return }
        requestRemoval(entry)
    }

    private func updateHover(at point: CGPoint?) {
        let count = layoutSnapshot?.bindings.entries.count ?? 0
        let index = point.flatMap { row(at: $0, count: count) }
        let button = dragging ? nil : index.flatMap { removalButtons[$0] }
        if button !== hoveredButton {
            hoveredButton?.isHidden = true
            hoveredButton = button
            window?.invalidateCursorRects(for: self)
        }
        if let button, let point {
            button.show(underPointer: button.frame.contains(point))
        }
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { updateHover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { updateHover(at: nil) }

    @objc private func windowResigned(_ notification: Notification) {
        cancelOperation(nil)
        updateHover(at: nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateHover(at: nil)
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(windowResigned(_:)),
                               name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    override func resetCursorRects() {
        guard let layoutSnapshot, layoutSnapshot.bindings.entries.count > 1 else { return }
        addCursorRect(bounds.intersection(visibleRect), cursor: dragging ? .closedHand : .openHand)
        if let button = hoveredButton, visibleRect.intersects(button.frame) {
            addCursorRect(button.frame.intersection(visibleRect), cursor: .arrow)
        }
    }

    private func row(at point: CGPoint, count: Int) -> Int? {
        guard count > 0, bounds.height > 0, bounds.contains(point), visibleRect.contains(point) else { return nil }
        let index = Int((point.y - bounds.minY) / bounds.height * CGFloat(count))
        return (0..<count).contains(index) ? index : nil
    }

    override func mouseDown(with event: NSEvent) {
        cancelOperation(nil)
        let point = convert(event.locationInWindow, from: nil)
        guard let layoutSnapshot, layoutSnapshot.bindings.entries.count > 1,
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
            updateHover(at: nil)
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
