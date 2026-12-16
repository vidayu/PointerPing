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
