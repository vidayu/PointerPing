import CoreGraphics
import Foundation

enum PointerAction: Hashable, Sendable, Codable {
    case jump(Int), locate, goBack

    static let defaults: [Self] = [.jump(1), .jump(2), .jump(3), .locate, .goBack]
}

enum PointerFailure: Error, Equatable {
    case noReturnPoint, unassigned, offline, unknownIdentity, outOfBounds
    case moveFailed, unconfirmed, layoutUnavailable
}

struct PointerResult: Equatable {
    // On success this is the observed position in Quartz logical points.
    let point: CGPoint?
    let failure: PointerFailure?
    let moved: Bool

    init(point: CGPoint, moved: Bool = false) {
        self.point = point
        self.moved = moved
        failure = nil
    }

    init(failure: PointerFailure) {
        point = nil
        moved = false
        self.failure = failure
    }
}

struct PointerActions {
    private(set) var returnPoint: DisplayLocation?

    // Both callbacks use Quartz coordinates. Only an explicit action reads the pointer.
    mutating func perform(
        _ action: PointerAction, in layout: DisplayLayout?,
        read: () -> CGPoint, move: (CGPoint) -> Bool
    ) -> PointerResult {
        do {
            let current: DisplayLayout
            let destination: CGPoint
            switch action {
            case .locate:
                let point = read()
                guard point.x.isFinite, point.y.isFinite else { return PointerResult(failure: .unconfirmed) }
                return PointerResult(point: point)
            case .jump(let number):
                guard let layout else { return PointerResult(failure: .layoutUnavailable) }
                current = layout
                destination = try current.center(of: number)
            case .goBack:
                guard let returnPoint else { return PointerResult(failure: .noReturnPoint) }
                guard let layout else { return PointerResult(failure: .layoutUnavailable) }
                current = layout
                destination = try current.point(for: returnPoint)
            }

            let before = read()
            let origin: DisplayLocation
            do {
                origin = try current.location(at: before)
            } catch DisplayLayoutError.outOfBounds where action == .goBack {
                // The return point was valid, but the current pointer could not be located.
                return PointerResult(failure: .unconfirmed)
            }
            let target = try current.location(at: destination)
            let alreadyThere = action == .goBack ? before == destination : Self.matches(before, destination)
            if origin.uuid == target.uuid, alreadyThere {
                if action == .goBack { returnPoint = nil }
                return PointerResult(point: before)
            }

            guard move(destination) else { return PointerResult(failure: .moveFailed) }
            let after = read()
            guard after != before, Self.matches(after, destination),
                  (try? current.location(at: after))?.uuid == target.uuid else {
                return PointerResult(failure: .unconfirmed)
            }
            // Failed moves, including inaccurate readbacks, leave the previous record intact.
            returnPoint = action == .goBack ? nil : origin
            return PointerResult(point: after, moved: true)
        } catch DisplayLayoutError.unassigned {
            return PointerResult(failure: .unassigned)
        } catch DisplayLayoutError.offline {
            return PointerResult(failure: .offline)
        } catch DisplayLayoutError.outOfBounds {
            return PointerResult(failure: .outOfBounds)
        } catch {
            return PointerResult(failure: .unknownIdentity)
        }
    }

    private static func matches(_ point: CGPoint, _ target: CGPoint) -> Bool {
        // NSEvent can return sub-point positions. A warp can truncate to a whole point,
        // even on a Retina display. An integral target still requires an exact match.
        func matchesAxis(_ actual: CGFloat, _ expected: CGFloat) -> Bool {
            actual == expected || actual == expected.rounded(.down) ||
                actual == expected.rounded(.towardZero) || actual == expected.rounded()
        }
        return matchesAxis(point.x, target.x) && matchesAxis(point.y, target.y)
    }
}
