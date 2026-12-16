import AppKit
import QuartzCore

@MainActor
extension HighlightStyle {
    func animate(on pulse: CALayer, color: NSColor, duration: TimeInterval) {
        let bounds = pulse.bounds
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        // Interpolate paths so the strokes and corner lengths stay constant as they close in.
        let shape: CAShapeLayer
        let start: CGPath
        switch self {
        case .focusRing:
            start = circle(center, radius: 58)
            shape = stroke(circle(center, radius: 26), on: pulse, width: 1.8, color: color)
            shape.fillColor = color.withAlphaComponent(0.07).cgColor
            shape.shadowColor = color.cgColor
            shape.shadowOpacity = 0.5
            shape.shadowRadius = 3
            shape.shadowOffset = .zero
        case .corners:
            start = brackets(center, offset: 54)
            shape = stroke(brackets(center, offset: 23), on: pulse, width: 2.8, color: color)
            shape.lineCap = .round
        case .classic:
            expandRing(on: pulse, color: color, duration: duration)
            return
        }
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
        pulse.add(fade, forKey: "ping")
    }

    @discardableResult
    private func stroke(_ path: CGPath, on pulse: CALayer, width: CGFloat, color: NSColor) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.frame = pulse.bounds
        layer.contentsScale = pulse.contentsScale
        layer.path = path
        layer.fillColor = nil
        layer.lineWidth = width
        layer.strokeColor = color.cgColor
        pulse.addSublayer(layer)
        return layer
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

    private func expandRing(on pulse: CALayer, color: NSColor, duration: TimeInterval) {
        let path = CGPath(ellipseIn: pulse.bounds.insetBy(dx: 6, dy: 6), transform: nil)
        stroke(path, on: pulse, width: 9, color: .black.withAlphaComponent(0.6))
        stroke(path, on: pulse, width: 7, color: .white)
        stroke(path, on: pulse, width: 5, color: color)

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
