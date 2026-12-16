import AppKit
import QuartzCore

// One window owns both kinds of feedback. Ordering it never activates the app.
class FeedbackPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private let pulse = CALayer()
    private let accent = CAShapeLayer()
    private let notice = NoticeView()
    private var sequence = FeedbackSequence()
    private var dismissal: Task<Void, Never>?

    init(diameter: CGFloat = 160) {
        let rect = CGRect(x: 0, y: 0, width: diameter, height: diameter)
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

        let view = NSView(frame: rect)
        view.wantsLayer = true
        contentView = view
        pulse.bounds = rect
        pulse.opacity = 0
        view.layer?.addSublayer(pulse)
        let circle = CGPath(ellipseIn: rect.insetBy(dx: 6, dy: 6), transform: nil)
        // Keep the two contrasting outlines visible on light and dark backgrounds.
        for (layer, width, color) in [(CAShapeLayer(), 9.0, NSColor.black.withAlphaComponent(0.6)),
                                      (CAShapeLayer(), 7.0, NSColor.white),
                                      (accent, 5.0, NSColor.systemBlue)] {
            layer.frame = rect
            layer.path = circle
            layer.fillColor = nil
            layer.lineWidth = width
            layer.strokeColor = color.cgColor
            pulse.addSublayer(layer)
        }
        view.addSubview(notice)
        notice.isHidden = true
    }

    // A ring at a screen edge may be clipped. Its center must stay on the pointer.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func dismiss() {
        present(.none)
    }

    func present(_ feedback: PointerFeedback, pointer: CGPoint? = nil) {
        let token = sequence.advance()
        dismissal?.cancel()
        dismissal = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        pulse.removeAllAnimations()
        notice.layer?.removeAllAnimations()
        notice.isHidden = true
        if isVisible { orderOut(nil) }

        let duration: TimeInterval
        switch feedback {
        case .none:
            return
        case .ring(let center, let preferences):
            duration = preferences.duration
            let size = pulse.bounds.size
            let origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
            setFrame(CGRect(origin: origin, size: size), display: false)
            pulse.position = CGPoint(x: center.x - frame.minX, y: center.y - frame.minY)
            accent.strokeColor = preferences.color.nsColor.cgColor
            animateRing(duration: duration)
        case .notice(let text):
            let point = pointer ?? NSEvent.mouseLocation
            let screens = NSScreen.screens
            guard let screen = screens.first(where: { NSMouseInRect(point, $0.frame, false) })
                    ?? screens.first else { return }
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
        orderFrontRegardless()

        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            guard let self, sequence.isCurrent(token) else { return }
            dismiss()
        }
    }

    private func animateRing(duration: TimeInterval) {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.duration = duration
        grow.fromValue = 0.26
        grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.duration = duration
        fade.fromValue = 1
        fade.toValue = 0
        let animation = CAAnimationGroup()
        animation.animations = [grow, fade]
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulse.add(animation, forKey: "ping")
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
