import AppKit
import QuartzCore

@MainActor
final class HighlightAnimation {
    // The canvas has a fixed size for the lifetime of its panel. Only the selected
    // style's strokes are attached, and they stay attached between presentations.
    private struct Artwork {
        let strokes: [CAShapeLayer]
        let accent: CAShapeLayer
        let start: CGPath?
    }

    let layer = CALayer()
    private var cache: [HighlightStyle: Artwork] = [:]
    private var activeStroke: CAShapeLayer?

    init(diameter: CGFloat) {
        layer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        layer.opacity = 0
    }

    func stop() {
        // Removing the opacity animation restores zero opacity, even for a notice.
        layer.removeAnimation(forKey: "ping")
        activeStroke?.removeAnimation(forKey: "contract")
    }

    func play(_ preferences: HighlightPreferences, at point: CGPoint, scale: CGFloat) {
        layer.position = point
        layer.contentsScale = scale
        let artwork = artwork(for: preferences.style)
        let shape = artwork.accent
        if activeStroke !== shape {
            layer.sublayers = artwork.strokes
            activeStroke = shape
        }
        for stroke in artwork.strokes where stroke.contentsScale != scale {
            stroke.contentsScale = scale
        }
        let color = preferences.color.nsColor
        shape.strokeColor = color.cgColor
        if preferences.style == .focusRing {
            shape.fillColor = color.withAlphaComponent(0.07).cgColor
            shape.shadowColor = color.cgColor
        }

        let duration = preferences.duration
        guard let start = artwork.start else {
            expandRing(duration: duration)
            return
        }
        // Interpolate paths so the strokes and corner lengths stay constant as they close in.
        let contract = CABasicAnimation(keyPath: "path")
        contract.fromValue = start
        contract.toValue = shape.path
        contract.duration = duration * 0.8
        contract.timingFunction = CAMediaTimingFunction(controlPoints: 0.33, 1, 0.67, 1)
        shape.add(contract, forKey: "contract")

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.07, 0.56, 1]
        fade.duration = duration
        layer.add(fade, forKey: "ping")
    }

    private func artwork(for style: HighlightStyle) -> Artwork {
        if let cached = cache[style] { return cached }
        let bounds = layer.bounds
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        func stroke(_ path: CGPath, width: CGFloat) -> CAShapeLayer {
            let shape = CAShapeLayer()
            shape.frame = bounds
            shape.path = path
            shape.fillColor = nil
            shape.lineWidth = width
            return shape
        }

        let artwork: Artwork
        switch style {
        case .focusRing:
            let ring = stroke(circle(center, radius: 26), width: 1.8)
            ring.shadowOpacity = 0.5
            ring.shadowRadius = 3
            ring.shadowOffset = .zero
            artwork = Artwork(strokes: [ring], accent: ring, start: circle(center, radius: 58))
        case .corners:
            let corners = stroke(brackets(center, offset: 23), width: 2.8)
            corners.lineCap = .round
            artwork = Artwork(strokes: [corners], accent: corners, start: brackets(center, offset: 54))
        case .classic:
            let path = CGPath(ellipseIn: bounds.insetBy(dx: 6, dy: 6), transform: nil)
            let outer = stroke(path, width: 9)
            outer.strokeColor = NSColor.black.withAlphaComponent(0.6).cgColor
            let inner = stroke(path, width: 7)
            inner.strokeColor = NSColor.white.cgColor
            let ring = stroke(path, width: 5)
            artwork = Artwork(strokes: [outer, inner, ring], accent: ring, start: nil)
        }
        cache[style] = artwork
        return artwork
    }

    private func circle(_ center: CGPoint, radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                 width: 2 * radius, height: 2 * radius), transform: nil)
    }

    private func brackets(_ center: CGPoint, offset: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for x in [-1, 1] as [CGFloat] {
            for y in [-1, 1] as [CGFloat] {
                let corner = CGPoint(x: center.x + x * offset, y: center.y + y * offset)
                path.move(to: CGPoint(x: corner.x, y: corner.y - y * 12))
                path.addLine(to: CGPoint(x: corner.x, y: corner.y - y * 5))
                path.addQuadCurve(to: CGPoint(x: corner.x - x * 5, y: corner.y), control: corner)
                path.addLine(to: CGPoint(x: corner.x - x * 12, y: corner.y))
            }
        }
        return path
    }

    private func expandRing(duration: TimeInterval) {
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
        layer.add(animation, forKey: "ping")
    }
}
