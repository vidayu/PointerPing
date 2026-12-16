import CoreGraphics
import Foundation
import XCTest

final class PointerFeedbackTests: XCTestCase {
    @MainActor
    private func feedback(
        _ action: PointerAction, _ result: PointerResult, _ preferences: HighlightPreferences
    ) -> PointerFeedback {
        PointerFeedback(action: action, result: result, coordinates: DisplayCoordinates(primaryHeight: 900),
                        preferences: preferences)
    }

    @MainActor
    func testDefaultHighlightUsesActualLandingEvenWhenAlreadyCentered() async {
        let settings = HighlightPreferences()
        XCTAssertTrue(settings.automatic)
        XCTAssertEqual(settings.color, .blue)
        XCTAssertEqual(settings.duration, 0.6)
        XCTAssertEqual(settings.style, .focusRing)
        let expected = PointerFeedback.highlight(center: CGPoint(x: -120.5, y: 930),
                                                preferences: settings, intent: .landing)
        for moved in [true, false] {
            let landing = PointerResult(point: CGPoint(x: -120.5, y: -30), moved: moved)
            XCTAssertEqual(feedback(.jump(2), landing, settings), expected)
            XCTAssertEqual(feedback(.goBack, landing, settings), expected)
        }
    }

    @MainActor
    func testTimingSeparatesLandingAndLocateForEveryPresetAndStyle() async {
        let presets = [(0.4, 0.3, 0.7), (0.6, 0.4, 1.0), (1.2, 0.6, 1.2)]
        for (stored, landingSeconds, locateSeconds) in presets {
            for style in HighlightStyle.allCases {
                let settings = HighlightPreferences(duration: stored, style: style)
                let landing = settings.timing(for: .landing)
                let locate = settings.timing(for: .locate)
                XCTAssertEqual(landing.duration, landingSeconds)
                XCTAssertEqual(landing.directionDuration, 0)
                XCTAssertEqual(locate.duration, locateSeconds)
                XCTAssertEqual(locate.directionDuration, locateSeconds / 2)
            }
        }
    }

    @MainActor
    func testLegacyFocusRingSettingsRoundTripWithoutChangingStoredValues() async throws {
        for stored in [0.4, 0.6, 1.2] {
            let json = #"{"automatic":false,"color":"紫色","duration":\#(stored),"style":"focusRing"}"#
            let data = Data(json.utf8)
            let settings = try JSONDecoder().decode(HighlightPreferences.self, from: data)
            XCTAssertEqual(settings, HighlightPreferences(automatic: false, color: .purple,
                                                          duration: stored, style: .focusRing))
            XCTAssertEqual(settings.style.title, "柔光收拢")
            let saved = try JSONEncoder().encode(settings)
            XCTAssertEqual(try JSONSerialization.jsonObject(with: saved) as? NSDictionary,
                           try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        }
    }

    @MainActor
    func testDisablingAutomaticHighlightStillAllowsLocate() async {
        var settings = HighlightPreferences()
        settings.automatic = false
        let result = PointerResult(point: CGPoint(x: 80, y: 100), moved: true)
        let locate = PointerResult(point: CGPoint(x: 80, y: 100))
        for style in HighlightStyle.allCases {
            settings.style = style
            XCTAssertEqual(feedback(.jump(1), result, settings), .none)
            XCTAssertEqual(feedback(.goBack, result, settings), .none)
            XCTAssertEqual(feedback(.locate, locate, settings),
                           .highlight(center: CGPoint(x: 80, y: 800), preferences: settings, intent: .locate))
        }
    }

    @MainActor
    func testEachHighlightKeepsThePositionAndPreferencesAtTriggerTime() async {
        var settings = HighlightPreferences()
        settings.color = .orange
        settings.duration = 1.2
        let first = settings
        let highlight = feedback(.locate, PointerResult(point: .zero), settings)
        settings.style = .corners
        settings.color = .purple
        settings.duration = 0.4
        let next = feedback(.locate, PointerResult(point: CGPoint(x: 60, y: 40)), settings)
        XCTAssertEqual(highlight, .highlight(center: CGPoint(x: 0, y: 900), preferences: first))
        XCTAssertEqual(next, .highlight(center: CGPoint(x: 60, y: 860), preferences: settings))
    }

    @MainActor
    func testFailuresShowDistinctNoticesEvenWithAutomaticHighlightOff() async {
        let failures: [(PointerAction, PointerFailure)] = [
            (.goBack, .noReturnPoint), (.goBack, .offline), (.jump(2), .offline),
            (.goBack, .outOfBounds), (.goBack, .unconfirmed), (.jump(1), .unassigned),
            (.jump(2), .unknownIdentity), (.jump(3), .moveFailed), (.jump(1), .layoutUnavailable)
        ]
        var settings = HighlightPreferences()
        var messages = Set<String>()
        for (action, reason) in failures {
            let result = PointerResult(failure: reason)
            let message = action.message(for: result)
            XCTAssertFalse(message.isEmpty)
            XCTAssertTrue(messages.insert(message).inserted)
            for automatic in [true, false] {
                settings.automatic = automatic
                XCTAssertEqual(feedback(action, result, settings), .notice(message))
            }
        }
    }

    @MainActor
    func testOnlyNewestDismissalCanHideFeedbackDuringBurst() async {
        var sequence = FeedbackSequence()
        let first = sequence.advance()
        XCTAssertTrue(sequence.isCurrent(first))
        let second = sequence.advance()
        let latest = sequence.advance()
        XCTAssertFalse(sequence.isCurrent(second))
        XCTAssertFalse(sequence.isCurrent(first))
        XCTAssertTrue(sequence.isCurrent(latest))
    }
}
