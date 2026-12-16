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

    func testLegacyOrUnknownJumpDestinationPreservesShortcutsAndHighlights() throws {
        let store = try makeStore()
        XCTAssertEqual(try store.load().jumpDestination, .center)
        var expected = Preferences()
        expected.shortcuts[.locate] = KeyCombo(keyCode: 0, flags: [.option, .command])
        expected.highlights = HighlightPreferences(automatic: false, color: .purple, duration: 1.2, style: .corners)
        let encoded = try JSONEncoder().encode(expected)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let destinations: [Any?] = [nil, NSNull(), "", "futureDestination", 42]
        for destination in destinations {
            fields["jumpDestination"] = destination
            let data = try JSONSerialization.data(withJSONObject: fields)
            store.defaults.set(data, forKey: key)
            XCTAssertEqual(try store.load(), expected)
            XCTAssertEqual(store.defaults.data(forKey: key), data)
        }
    }

    func testEachJumpDestinationRoundTrips() throws {
        let store = try makeStore()
        for destination in JumpDestination.allCases {
            var preferences = Preferences()
            preferences.jumpDestination = destination
            try store.save(preferences)
            XCTAssertEqual(try makeStore().load(), preferences)
        }
    }

    func testMissingOrUnknownStylePreservesExistingPreferences() throws {
        let store = try makeStore()
        XCTAssertEqual(try store.load().highlights.style, .focusRing)
        var expected = Preferences()
        expected.shortcuts[.locate] = KeyCombo(keyCode: 0, flags: [.option, .command])
        expected.highlights = HighlightPreferences(automatic: false, color: .green, duration: 1.2)
        let encoded = try JSONEncoder().encode(expected)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var highlights = try XCTUnwrap(fields["highlights"] as? [String: Any])
        for style in [nil, "futureStyle"] {
            highlights["style"] = style
            fields["highlights"] = highlights
            let data = try JSONSerialization.data(withJSONObject: fields)
            store.defaults.set(data, forKey: key)
            XCTAssertEqual(try store.load(), expected)
            XCTAssertEqual(store.defaults.data(forKey: key), data)
        }
    }

    func testEachHighlightStyleRoundTrips() throws {
        let store = try makeStore()
        for style in HighlightStyle.allCases {
            var preferences = Preferences()
            preferences.highlights.style = style
            try store.save(preferences)
            XCTAssertEqual(try makeStore().load(), preferences)
        }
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
