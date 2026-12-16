import AppKit
import QuartzCore

struct DirectionHint {
    let direction: DisplayDirection
    let frame: CGRect

    init?(direction: DisplayDirection, visibleFrame: CGRect) {
        let size: CGFloat = 80
        let inset = size / 2 + 22
        let area = visibleFrame.insetBy(dx: inset, dy: inset)
        guard !area.isEmpty else { return nil }
        let offset = direction.unitOffset
        let x = area.midX + offset.x * area.width / 2
        let y = area.midY + offset.y * area.height / 2
        self.direction = direction
        frame = CGRect(x: x.rounded() - size / 2, y: y.rounded() - size / 2, width: size, height: size)
    }

    @MainActor
    static func current(at point: CGPoint) -> [Self] {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return [] }
        // The system can expose a single logical screen for a group of mirrored displays.
        for screen in screens {
            guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber,
                  CGDisplayIsActive(number.uint32Value) != 0,
                  CGDisplayIsInMirrorSet(number.uint32Value) == 0 else { return [] }
        }
        let directions = DisplayDirection.guidance(at: point, in: screens.map(\.frame))
        return directions.compactMap { index, direction in
            Self(direction: direction, visibleFrame: screens[index].visibleFrame)
        }
    }
}

final class DirectionPanel: OverlayPanel {
    init(hint: DirectionHint, preferences: HighlightPreferences) {
        super.init(diameter: hint.frame.width)
        setFrame(hint.frame, display: false)

        let badge = CALayer()
        badge.frame = CGRect(origin: .zero, size: hint.frame.size).insetBy(dx: 15, dy: 15)
        badge.cornerRadius = badge.bounds.width / 2
        let color = preferences.color.nsColor
        badge.backgroundColor = (color.blended(withFraction: 0.16, of: .black) ?? color).cgColor
        badge.borderWidth = 1
        badge.borderColor = NSColor.white.withAlphaComponent(0.45).cgColor
        badge.shadowColor = NSColor.black.cgColor
        badge.shadowOpacity = 0.22
        badge.shadowRadius = 5
        badge.shadowOffset = CGSize(width: 0, height: -2)
        badge.contentsScale = backingScaleFactor
        badge.opacity = 0
        contentView?.layer?.addSublayer(badge)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: -11, y: 0))
        path.addLine(to: CGPoint(x: 11, y: 0))
        path.move(to: CGPoint(x: 1, y: 10))
        path.addLine(to: CGPoint(x: 11, y: 0))
        path.addLine(to: CGPoint(x: 1, y: -10))
        let arrow = CAShapeLayer()
        arrow.bounds = CGRect(x: -16, y: -16, width: 32, height: 32)
        arrow.path = path
        arrow.position = CGPoint(x: badge.bounds.midX, y: badge.bounds.midY)
        arrow.contentsScale = backingScaleFactor
        arrow.fillColor = nil
        arrow.strokeColor = NSColor.white.cgColor
        arrow.lineWidth = 3.5
        arrow.lineCap = .round
        arrow.lineJoin = .round
        let vector = hint.direction.unitOffset
        arrow.setAffineTransform(CGAffineTransform(rotationAngle: atan2(vector.y, vector.x)))
        badge.addSublayer(arrow)

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.07, 0.7, 1]
        fade.duration = preferences.duration
        badge.add(fade, forKey: "direction")
    }
}
