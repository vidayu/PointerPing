import AppKit
import QuartzCore

extension DirectionHint {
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
            Self(direction: direction, visibleFrame: screens[index].visibleFrame, target: point)
        }
    }
}

final class DirectionPanel: OverlayPanel {
    init(hint: DirectionHint, preferences: HighlightPreferences) {
        super.init(diameter: hint.frame.width, center: CGPoint(x: hint.frame.midX, y: hint.frame.midY))
        setFrame(hint.frame, display: false)

        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: hint.frame.size)
        group.opacity = 0
        let normal = hint.outward
        let glow = edgeGlow(in: group.bounds, normal: normal, color: preferences.color.nsColor)
        group.addSublayer(glow)
        let arrow = chevron(angle: hint.angle)
        arrow.position = CGPoint(x: group.bounds.midX + normal.x * 15, y: group.bounds.midY + normal.y * 15)
        group.addSublayer(arrow)
        contentView?.layer?.addSublayer(group)

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.11, 0.6, 1]
        fade.duration = preferences.timing(for: .locate).directionDuration
        group.add(fade, forKey: "direction")
    }

    // One gradient spreads the edge light inward. Its mask softens both ends
    // of the strip without blurring a full screen or sampling the desktop.
    private func edgeGlow(in bounds: CGRect, normal: CGPoint, color: NSColor) -> CAGradientLayer {
        let glow = CAGradientLayer()
        glow.frame = bounds
        glow.contentsScale = backingScaleFactor
        glow.startPoint = CGPoint(x: 0.5 + normal.x / 2, y: 0.5 + normal.y / 2)
        glow.endPoint = CGPoint(x: 0.5 - normal.x / 2, y: 0.5 - normal.y / 2)
        let highlight = color.blended(withFraction: 0.42, of: .white) ?? color
        glow.colors = [highlight.cgColor, color.cgColor, color.withAlphaComponent(0.62).cgColor,
                       color.withAlphaComponent(0.27).cgColor, color.withAlphaComponent(0).cgColor]
        glow.locations = [0, 0.026, 0.05, 0.44, 1]

        let taper = CAGradientLayer()
        taper.frame = bounds
        taper.contentsScale = backingScaleFactor
        taper.startPoint = CGPoint(x: 0.5 - normal.y / 2, y: 0.5 - normal.x / 2)
        taper.endPoint = CGPoint(x: 0.5 + normal.y / 2, y: 0.5 + normal.x / 2)
        taper.colors = [0, 0.15, 0.68, 1, 0.68, 0.15, 0].map { NSColor.black.withAlphaComponent($0).cgColor }
        glow.mask = taper
        return glow
    }

    private func chevron(angle: CGFloat) -> CAShapeLayer {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -6, y: 11))
        path.addLine(to: CGPoint(x: 5, y: 0))
        path.addLine(to: CGPoint(x: -6, y: -11))
        let arrow = CAShapeLayer()
        arrow.bounds = CGRect(x: -16, y: -16, width: 32, height: 32)
        arrow.path = path
        arrow.contentsScale = backingScaleFactor
        arrow.fillColor = nil
        arrow.strokeColor = NSColor.white.cgColor
        arrow.lineWidth = 3.5
        arrow.lineCap = .round
        arrow.lineJoin = .round
        arrow.shadowColor = NSColor.black.cgColor
        arrow.shadowOpacity = 0.65
        arrow.shadowRadius = 2.5
        arrow.shadowOffset = CGSize(width: 0, height: -0.75)
        arrow.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        return arrow
    }
}
