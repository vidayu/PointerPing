import AppKit
import QuartzCore

// All feedback windows must stay passive, including on other displays.
class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(diameter: CGFloat, center: CGPoint? = nil) {
        let origin = center.map { CGPoint(x: $0.x - diameter / 2, y: $0.y - diameter / 2) } ?? .zero
        let rect = CGRect(origin: origin, size: CGSize(width: diameter, height: diameter))
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                              .canJoinAllApplications, .ignoresCycle]

        contentView = NSView(frame: CGRect(origin: .zero, size: rect.size))
        contentView?.wantsLayer = true
    }

    // Edge clipping is fine, but the highlight must stay centered on the pointer.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

class FeedbackPanel: OverlayPanel {
    private let highlight: HighlightAnimation
    private let notice = NoticeView()
    private var sequence = FeedbackSequence()
    private var dismissal: Task<Void, Never>?
    private(set) var isLocating = false
    private(set) var directionPanels: [DirectionPanel] = []

    override init(diameter: CGFloat = 192, center: CGPoint? = nil) {
        highlight = HighlightAnimation(diameter: diameter)
        super.init(diameter: diameter, center: center)
        contentView?.layer?.addSublayer(highlight.layer)
        notice.isHidden = true
        contentView?.addSubview(notice)
    }

    func showOverlay(_ panel: OverlayPanel) {
        panel.orderFrontRegardless()
    }

    func dismiss() {
        guard isLocating || dismissal != nil else { return }
        present(.none)
    }

    func present(_ feedback: PointerFeedback, pointer: CGPoint? = nil, directions: [DirectionHint] = [],
                 pendingHold: Bool = false) {
        let token = sequence.advance()
        dismissal?.cancel()
        dismissal = nil
        isLocating = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        contentView?.layer?.removeAnimation(forKey: "release")
        highlight.stop()
        notice.layer?.removeAllAnimations()
        notice.isHidden = true
        for panel in directionPanels { panel.dismiss() }
        directionPanels.removeAll()

        let duration: TimeInterval
        switch feedback {
        case .none:
            if isVisible { orderOut(nil) }
            return
        case .highlight(let center, let preferences, let intent):
            isLocating = intent == .locate
            let timing = preferences.timing(for: intent)
            duration = timing.duration
            let size = highlight.layer.bounds.size
            let origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
            setFrame(CGRect(origin: origin, size: size), display: false)
            let localCenter = CGPoint(x: center.x - frame.minX, y: center.y - frame.minY)
            highlight.play(preferences, timing: timing, at: localCenter, scale: backingScaleFactor,
                           pendingHold: isLocating && pendingHold)
            for hint in directions where intent == .locate {
                let arrow = DirectionPanel(hint: hint, preferences: preferences, awaitingRelease: pendingHold)
                directionPanels.append(arrow)
                showOverlay(arrow)
            }
        case .notice(let text):
            let point = pointer ?? NSEvent.mouseLocation
            let screens = NSScreen.screens
            guard let screen = screens.first(where: { NSMouseInRect(point, $0.frame, false) })
                    ?? screens.first else {
                if isVisible { orderOut(nil) }
                return
            }
            duration = 1.6
            let frame = notice.prepare(text: text, in: screen.visibleFrame)
            setFrame(frame, display: false)
            notice.frame = CGRect(origin: .zero, size: frame.size)
            notice.isHidden = false
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.06, 0.85, 1]
            fade.duration = duration
            fade.isRemovedOnCompletion = false
            fade.fillMode = .forwards
            notice.layer?.add(fade, forKey: "notice")
        }
        // Replacing a pulse on the same screen must not order the window out and back in.
        if !isVisible { showOverlay(self) }
        // The presenter owns all deadlines for shortcut locates, including short taps.
        if isLocating && pendingHold { return }

        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            guard let self, sequence.isCurrent(token) else { return }
            dismiss()
        }
    }

    func finishTap(elapsed: TimeInterval) {
        guard isLocating else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        highlight.finishTap(elapsed: elapsed)
        for arrow in directionPanels { arrow.finishTap(elapsed: elapsed) }
    }

    func hold(elapsed: TimeInterval) {
        guard isLocating else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.hold(elapsed: elapsed)
        CATransaction.commit()
    }

    func fadeOut(duration: TimeInterval) {
        guard isLocating else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // Fade the container so an in-flight contraction can finish without snapping.
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = duration
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        contentView?.layer?.add(fade, forKey: "release")
        for arrow in directionPanels { arrow.fadeOut(duration: duration) }
    }
}

private final class NoticeView: NSView {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.94).cgColor
        layer?.cornerRadius = 13
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor

        let icon = NSImageView(frame: CGRect(x: 14, y: 13, width: 18, height: 18))
        icon.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        icon.contentTintColor = .white
        addSubview(icon)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func prepare(text: String, in visibleFrame: CGRect) -> CGRect {
        label.stringValue = text
        label.sizeToFit()
        let width = min(ceil(label.frame.width) + 58, max(1, visibleFrame.width - 24))
        label.frame = CGRect(x: 40, y: (22 - label.frame.height / 2).rounded(),
                             width: max(0, width - 56), height: label.frame.height)
        let topInset = min(100, visibleFrame.height * 0.12)
        return CGRect(x: (visibleFrame.midX - width / 2).rounded(),
                      y: (visibleFrame.maxY - topInset - 44).rounded(), width: width, height: 44)
    }
}
