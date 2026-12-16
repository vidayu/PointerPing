import AppKit
import XCTest

final class PreferenceStoreTests: XCTestCase {
    private let suite = "PointerPingTests.\(UUID().uuidString)"
    private let key = "PointerPing.preferences.v1"

    private func makeStore() throws -> PreferenceStore {
        PreferenceStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testCorruptDataIsNotTreatedAsFirstLaunch() throws {
        let store = try makeStore()
        XCTAssertEqual(try store.load(), Preferences())
        store.defaults.set("invalid", forKey: key)
        XCTAssertThrowsError(try store.load())
        let truncated = Data("{".utf8)
        store.defaults.set(truncated, forKey: key)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(store.defaults.data(forKey: key), truncated)
    }

    func testInvalidPreferencesCannotLoadOrReachRegistration() throws {
        let store = try makeStore()
        var duplicate = Preferences()
        duplicate.shortcuts[.goBack] = duplicate.shortcuts[.locate]
        var missing = Preferences()
        missing.shortcuts.removeValue(forKey: .jump(2))
        var invalidKey = Preferences()
        invalidKey.shortcuts[.locate] = KeyCombo(keyCode: 0, modifiers: 0)
        var invalidDuration = Preferences()
        invalidDuration.highlights.duration = -1
        for invalid in [duplicate, missing, invalidKey, invalidDuration] {
            let data = try JSONEncoder().encode(invalid)
            store.defaults.set(data, forKey: key)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.save(invalid) { XCTFail("Unexpected registration") })
            XCTAssertEqual(store.defaults.data(forKey: key), data)
        }
    }

    func testRejectedRegistrationPreservesPriorData() throws {
        enum Rejection: Error { case conflict }
        let store = try makeStore()
        let original = Preferences()
        try store.save(original)
        let saved = try XCTUnwrap(store.defaults.data(forKey: key))
        var edited = original
        edited.shortcuts[.locate] = KeyCombo(keyCode: 0, flags: [.option, .command])
        XCTAssertThrowsError(try store.save(edited) { throw Rejection.conflict }) {
            XCTAssertTrue($0 is Rejection)
        }
        XCTAssertEqual(store.defaults.data(forKey: key), saved)
        XCTAssertEqual(try makeStore().load(), original)
    }
}
