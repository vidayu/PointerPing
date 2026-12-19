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

    func testReadingOldDefaultsDoesNotRewriteStoredDataOrReplaceAnotherActionsC() throws {
        let store = try makeStore()
        var previous = Preferences.legacy
        previous.shortcuts[.goBack] = PointerAction.locate.defaultCombo
        previous.shortcuts[.jump(10)] = KeyCombo(keyCode: 1, flags: [.option, .command])
        previous.jumpDestination = .lastPosition
        previous.highlights = .init(automatic: false, color: .purple, style: .corners)
        for preferences in [Preferences.legacy, previous] {
            try store.save(preferences)
            let saved = try XCTUnwrap(store.defaults.data(forKey: key))
            XCTAssertEqual(try store.load(persistInitial: true), preferences)
            XCTAssertEqual(store.defaults.data(forKey: key), saved)
        }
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

    func testAdditionalShortcutsRoundTripWithoutChangingTheLegacyFive() throws {
        struct LegacyPreferences: Decodable {
            let shortcuts: [PointerAction: KeyCombo]
            let highlights: HighlightPreferences
            let jumpDestination: JumpDestination
        }
        let store = try makeStore()
        var saved = Preferences()
        saved.shortcuts[.goBack] = KeyCombo(keyCode: 12, flags: [.control, .command])
        saved.highlights = .init(color: .purple, style: .corners)
        saved.jumpDestination = .lastPosition
        try store.save(saved)

        var expanded = try store.load()
        expanded.shortcuts[.jump(4)] = KeyCombo(keyCode: 0, flags: [.option, .command])
        expanded.shortcuts[.jump(10)] = KeyCombo(keyCode: 1, flags: [.option, .command])
        try store.save(expanded)
        XCTAssertEqual(try store.load(), expanded)
        let data = try XCTUnwrap(store.defaults.data(forKey: key))
        let old = try JSONDecoder().decode(LegacyPreferences.self, from: data)
        XCTAssertEqual(old.shortcuts, saved.shortcuts)
        XCTAssertEqual(old.highlights, saved.highlights)
        XCTAssertEqual(old.jumpDestination, saved.jumpDestination)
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
        XCTAssertThrowsError(try store.load(persistInitial: true))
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
        var zero = Preferences()
        zero.shortcuts[.jump(0)] = PointerAction.jump(4).defaultCombo
        var negative = Preferences()
        negative.shortcuts[.jump(-1)] = PointerAction.jump(4).defaultCombo
        var duplicateExtra = Preferences()
        duplicateExtra.shortcuts[.jump(10)] = duplicateExtra.shortcuts[.goBack]
        for invalid in [duplicate, missing, invalidKey, invalidDuration, zero, negative, duplicateExtra] {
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
