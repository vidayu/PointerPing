import AppKit
import QuartzCore

@MainActor
final class HighlightAnimation {
    // Each panel keeps its paths, glow and strokes across repeated jumps.
    private struct Artwork {
        let layers: [CALayer]
        let accent: CAShapeLayer
        var locateStart: CGPath?
        var landingStart: CGPath?
        var glow: CAGradientLayer?
    }

    let layer = CALayer()
    private var cache: [HighlightStyle: Artwork] = [:]
    private var active: Artwork?

    init(diameter: CGFloat) {
        layer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        layer.opacity = 0
    }

    func stop() {
        // Removing the opacity animation restores zero opacity, even for a notice.
        layer.removeAnimation(forKey: "ping")
        active?.accent.removeAnimation(forKey: "contract")
        active?.glow?.removeAnimation(forKey: "contract")
    }

    func play(_ preferences: HighlightPreferences, timing: HighlightTiming, at point: CGPoint, scale: CGFloat) {
        layer.position = point
        layer.contentsScale = scale
        let artwork = artwork(for: preferences.style)
        let shape = artwork.accent
        if active?.accent !== shape {
            layer.sublayers = artwork.layers
            active = artwork
        }
        for stroke in artwork.layers where stroke.contentsScale != scale {
            stroke.contentsScale = scale
        }
        let color = preferences.color.nsColor
        shape.strokeColor = color.cgColor
        let locating = timing.intent == .locate
        guard let start = locating ? artwork.locateStart : artwork.landingStart else {
            expandRing(timing: timing)
            return
        }
        if let glow = artwork.glow {
            shape.lineWidth = locating ? 2.6 : 2
            animateGlow(glow, color: color, from: start.boundingBoxOfPath.width / 2, timing: timing)
        }
        // Interpolate paths so the strokes and corner lengths stay constant as they close in.
        let contract = CABasicAnimation(keyPath: "path")
        contract.fromValue = start
        contract.toValue = shape.path
        contract.duration = timing.contractionDuration
        contract.timingFunction = .init(name: .easeOut)
        shape.add(contract, forKey: "contract")

        layer.add(opacityAnimation(timing), forKey: "ping")
    }

    private func opacityAnimation(_ timing: HighlightTiming) -> CAKeyframeAnimation {
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.055, NSNumber(value: timing.fadeStart), 1]
        fade.duration = timing.duration
        return fade
    }

    // A narrow light rim just inside the colored stroke and a broad, fading
    // shoulder outside it. The transparent center never covers the cursor.
    private static let ringRadius: CGFloat = 28

    private func animateGlow(_ glow: CAGradientLayer, color: NSColor, from radius: CGFloat,
                             timing: HighlightTiming) {
        let half = layer.bounds.width / 2
        func stops(at r: CGFloat) -> [NSNumber] {
            [r - 3.2, r - 2.4, r - 1, r + 2, r + 9, r + 16, r + 24].map {
                NSNumber(value: Double(min(1, max(0, $0 / half))))
            }
        }
        let white = NSColor.white
        glow.colors = [white.withAlphaComponent(0), white.withAlphaComponent(0.95),
                       white.withAlphaComponent(0.9), color.withAlphaComponent(0.42),
                       color.withAlphaComponent(0.21), color.withAlphaComponent(0.06),
                       color.withAlphaComponent(0)].map(\.cgColor)
        glow.opacity = timing.intent == .locate ? 1 : 0.62
        glow.locations = stops(at: Self.ringRadius)
        let contract = CABasicAnimation(keyPath: "locations")
        contract.fromValue = stops(at: radius)
        contract.toValue = glow.locations
        contract.duration = timing.contractionDuration
        contract.timingFunction = .init(name: .easeOut)
        glow.add(contract, forKey: "contract")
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
            let glow = CAGradientLayer()
            glow.frame = bounds
            glow.type = .radial
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            let ring = stroke(circle(center, radius: Self.ringRadius), width: 2.6)
            artwork = Artwork(layers: [glow, ring], accent: ring,
                              locateStart: circle(center, radius: 70),
                              landingStart: circle(center, radius: 46), glow: glow)
        case .corners:
            let corners = stroke(brackets(center, offset: 23), width: 2.8)
            corners.lineCap = .round
            artwork = Artwork(layers: [corners], accent: corners,
                              locateStart: brackets(center, offset: 54), landingStart: brackets(center, offset: 39))
        case .classic:
            let path = CGPath(ellipseIn: bounds.insetBy(dx: 6, dy: 6), transform: nil)
            let outer = stroke(path, width: 9)
            outer.strokeColor = NSColor.black.withAlphaComponent(0.6).cgColor
            let inner = stroke(path, width: 7)
            inner.strokeColor = NSColor.white.cgColor
            let ring = stroke(path, width: 5)
            artwork = Artwork(layers: [outer, inner, ring], accent: ring)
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

    private func expandRing(timing: HighlightTiming) {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.duration = timing.duration
        grow.fromValue = 0.26
        grow.toValue = timing.intent == .locate ? 1.0 : 0.72
        grow.timingFunction = .init(name: .easeOut)
        let animation = CAAnimationGroup()
        animation.animations = [grow, opacityAnimation(timing)]
        animation.duration = timing.duration
        layer.add(animation, forKey: "ping")
    }
}
