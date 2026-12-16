import CoreGraphics

enum DisplayDirection: CaseIterable, Sendable {
    case left, right, up, down, upLeft, upRight, downLeft, downRight

    // AppKit coordinates, with positive Y pointing up.
    var unitOffset: CGPoint {
        switch self {
        case .left: CGPoint(x: -1, y: 0)
        case .right: CGPoint(x: 1, y: 0)
        case .up: CGPoint(x: 0, y: 1)
        case .down: CGPoint(x: 0, y: -1)
        case .upLeft: CGPoint(x: -1, y: 1)
        case .upRight: CGPoint(x: 1, y: 1)
        case .downLeft: CGPoint(x: -1, y: -1)
        case .downRight: CGPoint(x: 1, y: -1)
        }
    }

    // The coarse direction chooses the edge. DirectionHint derives the precise
    // position and angle from the pointer, independently of shortcut numbers.
    static func guidance(at point: CGPoint, in frames: [CGRect]) -> [Int: DisplayDirection] {
        guard frames.count > 1 else { return [:] }
        for (index, frame) in frames.enumerated() {
            guard frame.size.width > 0, frame.size.height > 0,
                  frame.minX.isFinite, frame.maxX.isFinite, frame.minY.isFinite, frame.maxY.isFinite,
                  frames[..<index].allSatisfy({ $0.intersection(frame).isEmpty }) else { return [:] }
        }

        // Match NSMouseInRect in a non-flipped view. Shared edges belong to the right or lower screen.
        guard let target = frames.first(where: {
            $0.minX <= point.x && point.x < $0.maxX && $0.minY < point.y && point.y <= $0.maxY
        }) else { return [:] }

        var result: [Int: DisplayDirection] = [:]
        for (index, source) in frames.enumerated() where source != target {
            // Keep staggered side-by-side displays on their shared left/right axis.
            let offset = CGPoint(
                x: source.maxX <= target.minX ? 1 : (source.minX >= target.maxX ? -1 : 0),
                y: source.maxY <= target.minY ? 1 : (source.minY >= target.maxY ? -1 : 0)
            )
            result[index] = allCases.first { $0.unitOffset == offset }
        }
        return result
    }
}

struct DirectionHint {
    let frame: CGRect
    let angle: CGFloat
    let outward: CGPoint

    init?(direction: DisplayDirection, visibleFrame area: CGRect, target: CGPoint) {
        let depth: CGFloat = 88
        let length: CGFloat = 208
        guard area.size.width >= depth, area.size.height >= depth,
              area.minX.isFinite, area.maxX.isFinite, area.minY.isFinite, area.maxY.isFinite else { return nil }
        let dx = target.x - area.midX
        let dy = target.y - area.midY
        let side = direction.unitOffset
        guard dx.isFinite, dy.isFinite,
              side.x == 0 || dx * side.x >= area.width / 2,
              side.y == 0 || dy * side.y >= area.height / 2 else { return nil }

        // Only a diagonal arrangement has two candidate edges. Pick the one
        // intersected first by a ray from the visible center to the actual tip.
        let verticalEdge = side.x != 0 && (side.y == 0 || abs(dx) / area.width >= abs(dy) / area.height)
        let t = verticalEdge ? area.width / (2 * abs(dx)) : area.height / (2 * abs(dy))
        let width = verticalEdge ? depth : min(length, area.width)
        let height = verticalEdge ? min(length, area.height) : depth
        let x = (area.midX + dx * t - width / 2).rounded()
        let y = (area.midY + dy * t - height / 2).rounded()
        frame = CGRect(x: min(max(x, area.minX), area.maxX - width),
                       y: min(max(y, area.minY), area.maxY - height), width: width, height: height)
        outward = verticalEdge ? CGPoint(x: side.x, y: 0) : CGPoint(x: 0, y: side.y)
        angle = atan2(dy, dx)
    }
}
