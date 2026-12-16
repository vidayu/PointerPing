import AppKit
import QuartzCore

@MainActor
final class JumpProbe {
    private lazy var ring = RingPanel(diameter: 160)

    func run(in layout: DisplayLayout) -> String {
        let before = NSEvent.mouseLocation
        let destination: CGPoint
        do {
            destination = try layout.center(of: 3)
            _ = try layout.location(at: layout.quartzPoint(fromAppKit: before))
        } catch DisplayLayoutError.unassigned {
            return "尚未绑定 3 号屏"
        } catch DisplayLayoutError.offline {
            return "3 号屏未连接"
        } catch DisplayLayoutError.outOfBounds {
            return "位置超出屏幕范围"
        } catch {
            return "无法确认屏幕身份，请核对屏幕列表"
        }
        let result = CGWarpMouseCursorPosition(destination)
        guard result == .success else { return "移动失败（\(result.rawValue)）" }

        let after = NSEvent.mouseLocation
        let center = layout.appKitPoint(fromQuartz: destination)
        guard abs(after.x - center.x) <= 1, abs(after.y - center.y) <= 1 else {
            return "未确认落点，请静止鼠标后重试"
        }
        ring.flash(at: center)
        return before == after ? "已在 3 号屏中心" : "已到达 3 号屏中心"
    }
}

private final class RingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private let pulse = CALayer()
    private var dismissal: Task<Void, Never>?
    private let duration: TimeInterval = 0.6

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
                               (7.0, NSColor.white), (5.0, NSColor.systemBlue)] {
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
