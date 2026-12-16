import CoreGraphics
import Foundation
import XCTest

final class DisplayBindingStoreTests: XCTestCase {
    private let suite = "PointerPingTests.\(UUID().uuidString)"
    private let key = "PointerPing.displayBindings.v1"

    private func makeStore() throws -> DisplayBindingStore {
        DisplayBindingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func screen(_ id: CGDirectDisplayID, _ uuid: UUID, x: CGFloat,
                        name: String = "Studio") -> DisplaySnapshot {
        DisplaySnapshot(id: id, uuid: uuid, name: name,
                        bounds: CGRect(x: x, y: 0, width: 1600, height: 900), scale: 1)
    }

    func testSwapPersistsAcrossRestartAndRearrangementWithoutRedirectingReturnPoint() throws {
        let a = UUID(), b = UUID(), c = UUID()
        let screens = [screen(1, a, x: 0), screen(2, b, x: 1600), screen(3, c, x: 3200)]
        var bindings = DisplayBindings()
        bindings.reconcile(with: screens)
        let before = DisplayLayout(displays: screens, bindings: bindings, primaryHeight: 900)
        let origin = try before.location(at: CGPoint(x: 120, y: 220))

        XCTAssertTrue(bindings.swapNumbers(1, 2))
        try makeStore().save(bindings)
        var restored = try makeStore().load()
        let rearranged = [screen(4, c, x: 0), screen(5, b, x: 1600), screen(6, a, x: 3200)]
        restored.reconcile(with: rearranged)
        XCTAssertEqual(restored.entries.map(\.uuid), [b, a, c])
        let after = DisplayLayout(displays: rearranged, bindings: restored, primaryHeight: 900)
        XCTAssertEqual(try after.center(of: 1), CGPoint(x: 2400, y: 450))
        XCTAssertEqual(try after.center(of: 2), CGPoint(x: 4000, y: 450))
        XCTAssertEqual(try after.point(for: origin), CGPoint(x: 3320, y: 220))
    }

    func testSwappingOfflineDisplayReservesItsNewNumberAndLabel() throws {
        let a = UUID(), b = UUID(), c = UUID()
        let online = screen(1, a, x: 0, name: "Main")
        var bindings = DisplayBindings()
        bindings.reconcile(with: [online, screen(2, b, x: 1600)])
        bindings.reconcile(with: [online])
        XCTAssertTrue(bindings.swapNumbers(2, 1))
        let newScreen = screen(2, c, x: 1600)
        bindings.reconcile(with: [online, newScreen])
        XCTAssertEqual(bindings.entries, [
            .init(number: 1, uuid: b, name: "Studio"),
            .init(number: 2, uuid: a, name: "Main"),
            .init(number: 3, uuid: c, name: "Studio")
        ])
        let offline = DisplayLayout(displays: [online, newScreen], bindings: bindings, primaryHeight: 900)
        XCTAssertThrowsError(try offline.center(of: 1)) { error in
            XCTAssertEqual(error as? DisplayLayoutError, .offline)
        }
        let reconnected = [online, newScreen, screen(9, b, x: -1600)]
        bindings.reconcile(with: reconnected)
        let after = DisplayLayout(displays: reconnected, bindings: bindings, primaryHeight: 900)
        XCTAssertEqual(try after.center(of: 1), CGPoint(x: -800, y: 450))
    }

    func testSameOrUnassignedNumbersLeaveBindingsUnchanged() {
        var bindings = DisplayBindings()
        bindings.reconcile(with: [screen(1, UUID(), x: 0), screen(2, UUID(), x: 1600)])
        let original = bindings
        for (first, second) in [(1, 1), (0, 2), (1, -1), (3, 1), (2, 3)] {
            XCTAssertFalse(bindings.swapNumbers(first, second))
            XCTAssertEqual(bindings, original)
        }
    }

    func testRestartPreservesOfflineIdentityAndUpdatesNameOnReconnect() throws {
        let a = UUID(), b = UUID()
        let bounds = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let first = DisplaySnapshot(id: 1, uuid: a, name: "Studio", bounds: bounds, scale: 1)
        let replacement = DisplaySnapshot(id: 1, uuid: b, name: "Studio", bounds: bounds, scale: 1)
        let reconnected = DisplaySnapshot(id: 9, uuid: a, name: "Office", bounds: bounds, scale: 1)

        let initial = try makeStore()
        var bindings = try initial.load()
        XCTAssertTrue(bindings.entries.isEmpty)
        bindings.reconcile(with: [first])
        bindings.reconcile(with: [replacement])
        try initial.save(bindings)

        let restarted = try makeStore()
        var restored = try restarted.load()
        XCTAssertEqual(restored, bindings)
        restored.reconcile(with: [reconnected])
        try restarted.save(restored)
        XCTAssertEqual(try makeStore().load().entries, [
            .init(number: 1, uuid: a, name: "Office"),
            .init(number: 2, uuid: b, name: "Studio")
        ])
    }

    func testWrongTypeAndCorruptJSONAreNotTreatedAsFirstLaunch() throws {
        let store = try makeStore()
        store.defaults.set("invalid", forKey: key)
        XCTAssertThrowsError(try store.load())
        let truncated = Data("{".utf8)
        store.defaults.set(truncated, forKey: key)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(store.defaults.data(forKey: key), truncated)
    }

    func testInvalidEntryRejectsEntireSavedMapping() throws {
        let store = try makeStore()
        let valid = DisplayBindings.Entry(number: 1, uuid: UUID(), name: "Studio")
        let zero = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        for invalid in [
            DisplayBindings.Entry(number: 1, uuid: UUID(), name: "Duplicate number"),
            .init(number: 2, uuid: valid.uuid, name: "Duplicate UUID"),
            .init(number: 0, uuid: UUID(), name: "Zero number"),
            .init(number: -1, uuid: UUID(), name: "Negative number"),
            .init(number: 2, uuid: zero, name: "Zero UUID")
        ] {
            let data = try JSONEncoder().encode(["entries": [valid, invalid]])
            store.defaults.set(data, forKey: key)
            XCTAssertThrowsError(try store.load(), invalid.name)
        }
    }
}
