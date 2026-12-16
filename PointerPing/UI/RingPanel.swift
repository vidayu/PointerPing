import AppKit
import QuartzCore

// The phase 3 app uses the original fixed appearance. No user settings yet.
@MainActor
struct HighlightPreferences {
    static let defaults = HighlightPreferences()
    var automatic = true
    var color: NSColor = .systemBlue
    var duration: TimeInterval = 0.6

    func shouldHighlight(_ action: PointerAction) -> Bool {
        automatic || action == .locate
    }
}

final class RingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private let pulse = CALayer()
    private var dismissal: Task<Void, Never>?
    private let duration = HighlightPreferences.defaults.duration

    init(diameter: CGFloat) {
        let rect = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                              .canJoinAllApplications, .ignoresCycle]

        let view = NSView(frame: rect)
        view.wantsLayer = true
        contentView = view
        pulse.frame = rect
        view.layer?.addSublayer(pulse)
        let circle = CGPath(ellipseIn: rect.insetBy(dx: 6, dy: 6), transform: nil)
        for (width, color) in [(9.0, NSColor.black.withAlphaComponent(0.55)),
                               (7.0, NSColor.white), (5.0, HighlightPreferences.defaults.color)] {
            let stroke = CAShapeLayer()
            stroke.frame = rect
            stroke.path = circle
            stroke.fillColor = nil
            stroke.lineWidth = width
            stroke.strokeColor = color.cgColor
            pulse.addSublayer(stroke)
        }
    }

    func flash(at center: CGPoint) {
        dismissal?.cancel()
        setFrameOrigin(CGPoint(x: center.x - frame.width / 2, y: center.y - frame.height / 2))
        orderFrontRegardless()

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
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        pulse.add(animation, forKey: "ping")

        dismissal = Task { [weak self, duration] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            self?.orderOut(nil)
        }
    }
}
