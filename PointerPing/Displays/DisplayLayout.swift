import CoreGraphics
import Foundation

struct DisplaySnapshot: Equatable {
    let id: CGDirectDisplayID
    let uuid: UUID?
    let name: String
    let bounds: CGRect  // Quartz desktop coordinates, in logical points.
    let scale: CGFloat  // For diagnostics only.
    var isBuiltIn = false

    var hasValidBounds: Bool {
        bounds.size.width > 0 && bounds.size.height > 0 &&
        bounds.minX.isFinite && bounds.minY.isFinite &&
        bounds.maxX.isFinite && bounds.maxY.isFinite
    }
}

struct DisplayLocation: Equatable {
    let uuid: UUID
    let offset: CGPoint  // From the display's top-left corner.
}

enum DisplayLayoutError: Error, Equatable {
    case unassigned, offline, unknownIdentity, outOfBounds
}

struct DisplayCoordinates {
    let primaryHeight: CGFloat

    func quartzPoint(fromAppKit point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    func appKitPoint(fromQuartz point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}

struct DisplayLayout: Equatable {
    let displays: [DisplaySnapshot]
    let bindings: DisplayBindings
    let primaryHeight: CGFloat

    var coordinates: DisplayCoordinates { DisplayCoordinates(primaryHeight: primaryHeight) }

    func canRemove(_ entry: DisplayBindings.Entry) -> Bool {
        guard bindings.entries.contains(entry),
              let online = DisplayBindings.identities(in: displays) else { return false }
        return !online.contains(entry.uuid)
    }

    func display(for uuid: UUID) throws -> DisplaySnapshot {
        let matches = displays.filter { $0.uuid == uuid }
        guard let screen = matches.first else { throw DisplayLayoutError.offline }
        guard matches.count == 1, uuid.isDisplayIdentity else {
            throw DisplayLayoutError.unknownIdentity
        }
        guard screen.hasValidBounds else { throw DisplayLayoutError.outOfBounds }
        return screen
    }

    func center(of number: Int) throws -> CGPoint {
        guard let entry = bindings.entries.first(where: { $0.number == number }) else {
            throw DisplayLayoutError.unassigned
        }
        let bounds = try display(for: entry.uuid).bounds
        let point = CGPoint(x: bounds.midX, y: bounds.midY)
        try checkOwner(of: point, expected: entry.uuid)
        return point
    }

    func location(at point: CGPoint) throws -> DisplayLocation {
        // CGRect.contains uses half-open bounds, so each shared edge has one owner.
        let owners = displays.filter { $0.hasValidBounds && $0.bounds.contains(point) }
        guard let screen = owners.first else { throw DisplayLayoutError.outOfBounds }
        guard owners.count == 1, let uuid = screen.uuid else {
            throw DisplayLayoutError.unknownIdentity
        }
        let bounds = try display(for: uuid).bounds
        let offset = CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
        return DisplayLocation(uuid: uuid, offset: offset)
    }

    func point(for location: DisplayLocation) throws -> CGPoint {
        let bounds = try display(for: location.uuid).bounds
        guard CGRect(origin: .zero, size: bounds.size).contains(location.offset) else {
            throw DisplayLayoutError.outOfBounds
        }
        let point = CGPoint(x: bounds.minX + location.offset.x, y: bounds.minY + location.offset.y)
        try checkOwner(of: point, expected: location.uuid)
        return point
    }

    private func checkOwner(of point: CGPoint, expected: UUID) throws {
        guard try location(at: point).uuid == expected else {
            throw DisplayLayoutError.unknownIdentity
        }
    }
}
