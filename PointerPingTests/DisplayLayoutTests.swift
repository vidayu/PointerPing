import CoreGraphics
import Foundation
import XCTest

final class DisplayLayoutTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()

    // All fixtures share a model name. IDs may change between snapshots.
    private func screen(
        _ id: CGDirectDisplayID, _ uuid: UUID?, x: CGFloat = 0, y: CGFloat = 0,
        width: CGFloat = 1600, height: CGFloat = 900, scale: CGFloat = 1
    ) -> DisplaySnapshot {
        DisplaySnapshot(id: id, uuid: uuid, name: "Studio",
                        bounds: CGRect(x: x, y: y, width: width, height: height), scale: scale)
    }

    private func layout(
        _ screens: [DisplaySnapshot], bindings: DisplayBindings = DisplayBindings(),
        primaryHeight: CGFloat = 900
    ) -> DisplayLayout {
        var updated = bindings
        updated.reconcile(with: screens)
        return DisplayLayout(displays: screens, bindings: updated, primaryHeight: primaryHeight)
    }

    func testInitialOrderUsesLeftEdgeThenTopEdgeInLogicalPoints() throws {
        let left = screen(9, a, x: -1080, y: -240, width: 1080, height: 1920, scale: 2)
        let above = screen(7, b, y: -1080, width: 1920, height: 1080)
        let main = screen(1, c, scale: 2)
        let desktop = layout([main, left, above])

        XCTAssertEqual(try desktop.center(of: 1), CGPoint(x: -540, y: 720))
        XCTAssertEqual(try desktop.center(of: 2), CGPoint(x: 960, y: -540))
        XCTAssertEqual(try desktop.center(of: 3), CGPoint(x: 800, y: 450))
        let quartz = CGPoint(x: -980.5, y: -80)
        let appKit = CGPoint(x: -980.5, y: 980)
        XCTAssertEqual(desktop.coordinates.quartzPoint(fromAppKit: appKit), quartz)
        XCTAssertEqual(desktop.coordinates.appKitPoint(fromQuartz: quartz), appKit)
    }

    func testOfflineNumberSurvivesRestartAndNewDisplayReusingRuntimeID() throws {
        let left = screen(1, a, x: -1600)
        let middle = screen(2, b)
        let right = screen(3, c, x: 1600)
        var bindings = DisplayBindings()
        bindings.reconcile(with: [right, middle, left])
        bindings.reconcile(with: [left, right])
        let data = try JSONEncoder().encode(bindings)
        let restored = try JSONDecoder().decode(DisplayBindings.self, from: data)
        XCTAssertEqual(restored, bindings)

        let replacement = screen(2, UUID())
        let offline = layout([left, replacement, right], bindings: restored)
        XCTAssertThrowsError(try offline.center(of: 2))
        XCTAssertEqual(try offline.center(of: 3), CGPoint(x: 2400, y: 450))
        XCTAssertEqual(try offline.center(of: 4), CGPoint(x: 800, y: 450))

        let reconnected = layout([right, screen(8, b), left], bindings: restored)
        XCTAssertEqual(try reconnected.center(of: 2), CGPoint(x: 800, y: 450))
    }

    func testIncompleteFirstSnapshotCannotShiftNumbers() throws {
        let left = screen(1, a, x: -1600)
        let right = screen(3, c, x: 1600)
        var bindings = DisplayBindings()
        for missing in [nil, UUID(uuidString: "00000000-0000-0000-0000-000000000000"), a] {
            XCTAssertFalse(bindings.reconcile(with: [left, screen(2, missing), right]))
            XCTAssertTrue(bindings.entries.isEmpty)
        }
        XCTAssertTrue(bindings.reconcile(with: [left, screen(2, b), right]))
        XCTAssertEqual(bindings.entries.map(\.uuid), [a, b, c])
    }

    func testAmbiguousOrMissingIdentityCannotCreateOrRedirectBinding() {
        let screenA = screen(1, a)
        let ambiguous = [screenA, screen(2, a, x: 1600), screen(3, nil, x: -1600)]
        var bindings = DisplayBindings()
        bindings.reconcile(with: ambiguous)
        XCTAssertTrue(bindings.entries.isEmpty)

        bindings.reconcile(with: [screenA])
        let previous = bindings
        bindings.reconcile(with: ambiguous)
        XCTAssertEqual(bindings, previous)
        let desktop = layout(ambiguous, bindings: bindings)
        XCTAssertThrowsError(try desktop.center(of: 1))
        XCTAssertThrowsError(try desktop.location(at: .zero))
        XCTAssertThrowsError(try desktop.location(at: CGPoint(x: -1, y: 0)))
        XCTAssertThrowsError(try desktop.point(for: DisplayLocation(uuid: a, offset: .zero)))
    }

    func testRearrangementAndPrimarySwitchPreserveLocalOffsetAndNumber() throws {
        let initial = [screen(1, a, x: -1920, width: 1920, height: 1080), screen(2, b)]
        var bindings = DisplayBindings()
        bindings.reconcile(with: initial)
        let original = layout(initial, bindings: bindings)
        let location = try original.location(at: CGPoint(x: -1720, y: 300))
        XCTAssertEqual(location, DisplayLocation(uuid: a, offset: CGPoint(x: 200, y: 300)))

        let moved = layout([screen(2, b), screen(5, a, x: 1600, scale: 2)], bindings: bindings)
        XCTAssertEqual(try moved.center(of: 1), CGPoint(x: 2400, y: 450))
        XCTAssertEqual(try moved.point(for: location), CGPoint(x: 1800, y: 300))

        let primary = layout([screen(5, a, height: 1080), screen(2, b, x: -1600)],
                             bindings: bindings, primaryHeight: 1080)
        let restored = try primary.point(for: location)
        XCTAssertEqual(restored, CGPoint(x: 200, y: 300))
        XCTAssertEqual(primary.coordinates.appKitPoint(fromQuartz: restored), CGPoint(x: 200, y: 780))
        XCTAssertEqual(primary.coordinates.quartzPoint(fromAppKit: CGPoint(x: 200, y: 780)), restored)
    }

    func testShrinkingDisplayRejectsOffsetEvenWhenNeighborCoversOldPoint() throws {
        let point = CGPoint(x: 1400, y: 800)
        let location = try layout([screen(1, a)]).location(at: point)
        let smaller = layout([screen(1, a, width: 1280), screen(2, b, x: 1280)])
        XCTAssertEqual(try smaller.location(at: point).uuid, b)
        XCTAssertThrowsError(try smaller.point(for: location))
        XCTAssertThrowsError(try layout([screen(2, b)]).point(for: location))
    }

    func testSharedEdgesBelongToScreenOnRightOrBelow() throws {
        let desktop = layout([screen(1, a), screen(2, b, x: 1600), screen(3, c, y: 900)])
        XCTAssertEqual(try desktop.location(at: .zero).uuid, a)
        XCTAssertEqual(try desktop.location(at: CGPoint(x: 1600, y: 0)).uuid, b)
        XCTAssertEqual(try desktop.location(at: CGPoint(x: 0, y: 900)).uuid, c)
        XCTAssertThrowsError(try desktop.location(at: CGPoint(x: 1600, y: 900)))
        for offset in [CGPoint(x: -1, y: 0), CGPoint(x: 1600, y: 0), CGPoint(x: 0, y: 900)] {
            XCTAssertThrowsError(try desktop.point(for: DisplayLocation(uuid: a, offset: offset)))
        }
    }

    func testOverlappingScreensRejectOnlyAmbiguousPoints() throws {
        let desktop = layout([screen(1, a), screen(2, b, x: 600)])
        let overlap = CGPoint(x: 800, y: 450)
        XCTAssertEqual(try desktop.location(at: .zero).uuid, a)
        XCTAssertThrowsError(try desktop.center(of: 1))
        XCTAssertThrowsError(try desktop.location(at: overlap))
        XCTAssertThrowsError(try desktop.point(for: DisplayLocation(uuid: a, offset: overlap)))
    }

    func testInvalidBoundsCannotClaimNumbersOrRestoreSavedLocations() {
        let original = layout([screen(1, a)])
        for invalid in [screen(1, a, width: -10), screen(1, a, height: 0),
                        screen(1, a, width: .infinity), screen(1, a, y: .nan)] {
            XCTAssertTrue(layout([invalid]).bindings.entries.isEmpty)
            let desktop = layout([invalid], bindings: original.bindings)
            XCTAssertThrowsError(try desktop.center(of: 1))
            XCTAssertThrowsError(try desktop.point(for: DisplayLocation(uuid: a, offset: .zero)))
        }
    }

    func testEmptyDesktopHasNoTarget() {
        let empty = layout([])
        XCTAssertThrowsError(try empty.center(of: 1))
        XCTAssertThrowsError(try empty.location(at: .zero))
        XCTAssertThrowsError(try empty.point(for: DisplayLocation(uuid: a, offset: .zero)))
    }
}
