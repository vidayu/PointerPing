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

    // Keys are indices in the supplied screen snapshot, independent of shortcut numbers.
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
            // Ignore differences in screen centers along axes where the screens overlap.
            let offset = CGPoint(
                x: source.maxX <= target.minX ? 1 : (source.minX >= target.maxX ? -1 : 0),
                y: source.maxY <= target.minY ? 1 : (source.minY >= target.maxY ? -1 : 0)
            )
            result[index] = allCases.first { $0.unitOffset == offset }
        }
        return result
    }
}
