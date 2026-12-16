import AppKit
import XCTest

@MainActor
private final class PanelRecorder {
    private(set) var panels: [OffscreenPanel] = []

    func makePanel(center: CGPoint?) -> FeedbackPanel {
        let panel = OffscreenPanel(center: center)
        panels.append(panel)
        return panel
    }
}

final class FeedbackPresenterTests: XCTestCase {
    @MainActor
    func testRepeatedJumpsKeepOneIndependentCornerLayerPerDisplay() async throws {
        let recorder = PanelRecorder()
        let presenter = FeedbackPresenter(displayID: { $0.x < 0 ? 71 : 43 }, makePanel: recorder.makePanel)
        defer { presenter.reset() }
        let settings = HighlightPreferences(style: .corners)
        var strokes: [CAShapeLayer] = []
        for index in 0..<100 {
            let side = index % 2
            let point = CGPoint(x: side == 0 ? 3600 : -512, y: 220 + index)
            presenter.present(.highlight(center: point, preferences: settings))
            let panel = try XCTUnwrap(recorder.panels.dropFirst(side).first)
            let pulse = try XCTUnwrap(panel.activePulse)
            let stroke = try XCTUnwrap(pulse.sublayers?.first as? CAShapeLayer)
            XCTAssertEqual(pulse.sublayers?.count, 1)
            XCTAssertNotNil(stroke.animation(forKey: "contract"))
            if index < 2 {
                strokes.append(stroke)
            } else {
                XCTAssertTrue(stroke === strokes[side])
            }
            if index > 0 {
                let previous = strokes[1 - side]
                XCTAssertFalse(stroke === previous)
                XCTAssertNil(previous.animation(forKey: "contract"))
                XCTAssertNil(previous.superlayer?.animation(forKey: "ping"))
            }
        }
        XCTAssertEqual(recorder.panels.count, 2)
    }

    @MainActor
    func testCurrentScreensReuseTheirOwnWindowsAcrossRepeatedRoundTrips() async throws {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { throw XCTSkip("No screen available") }
        let recorder = PanelRecorder()
        let presenter = FeedbackPresenter(makePanel: recorder.makePanel)
        defer { presenter.reset() }

        for screen in screens {
            let center = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
            presenter.present(.highlight(center: center, preferences: .init()))
        }
        XCTAssertEqual(recorder.panels.count, screens.count)
        for _ in 0..<5 {
            for (screen, panel) in zip(screens.reversed(), recorder.panels.reversed()) {
                // The top-left edge belongs to this screen, even when the panel straddles two.
                let point = CGPoint(x: screen.frame.minX, y: screen.frame.maxY)
                presenter.present(.highlight(center: point, preferences: .init()))
                XCTAssertEqual(panel.frame.midX, point.x, accuracy: 1)
                XCTAssertEqual(panel.frame.midY, point.y, accuracy: 1)
            }
        }
        XCTAssertEqual(recorder.panels.count, screens.count)
    }

    @MainActor
    func testRapidRoundTripClearsPreviousArrowsAndKeepsLatestHighlight() async throws {
        let recorder = PanelRecorder()
        let presenter = FeedbackPresenter(displayID: { $0.x < 0 ? 71 : 43 }, makePanel: recorder.makePanel)
        defer { presenter.reset() }
        let right = CGPoint(x: 3600, y: 220)
        let left = CGPoint(x: -512.5, y: 80.25)
        let hint = try XCTUnwrap(DirectionHint(direction: .right,
                                               visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                               target: right))
        presenter.present(.highlight(center: right, preferences: .init(duration: 0.4)), directions: [hint])
        let first = try XCTUnwrap(recorder.panels.first)
        await Task.yield()
        presenter.present(.highlight(center: left, preferences: .init()), directions: [hint])
        let second = try XCTUnwrap(recorder.panels.last)
        XCTAssertFalse(first === second)
        XCTAssertTrue(first.directionPanels.isEmpty)
        XCTAssertEqual(first.frame.midX, right.x)

        let latest = HighlightPreferences(duration: 1.2, style: .corners)
        presenter.present(.highlight(center: right, preferences: latest), directions: [hint])
        XCTAssertTrue(second.directionPanels.isEmpty)
        XCTAssertEqual(recorder.panels.count, 2)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(first.dismissals, 1)
        XCTAssertEqual(first.directionPanels.count, 1)
        presenter.present(.none)
        XCTAssertTrue(first.directionPanels.isEmpty)
    }

    @MainActor
    func testNoticesAndUnknownPointsDoNotMoveTheDisplayWindow() async throws {
        let recorder = PanelRecorder()
        let presenter = FeedbackPresenter(displayID: { $0.x < 0 ? nil : 42 }, makePanel: recorder.makePanel)
        defer { presenter.reset() }
        presenter.present(.none)
        XCTAssertTrue(recorder.panels.isEmpty)
        let known = PointerFeedback.highlight(center: CGPoint(x: 160, y: 140), preferences: .init())
        presenter.present(known)
        let original = try XCTUnwrap(recorder.panels.first)
        let frame = original.frame
        presenter.present(.notice("原屏未连接"))
        XCTAssertEqual(original.dismissals, 1)
        XCTAssertEqual(original.frame, frame)
        presenter.present(.highlight(center: CGPoint(x: -900, y: 200), preferences: .init()))
        XCTAssertEqual(original.frame, frame)
        XCTAssertEqual(recorder.panels.last?.frame.midX, -900)
        presenter.present(known)
        XCTAssertEqual(recorder.panels.count, 2)
        presenter.present(.none)
        XCTAssertEqual(original.dismissals, 2)
    }

    @MainActor
    func testResetRetiresAllWindowsBeforeDisplayIDsCanBeReused() async throws {
        let recorder = PanelRecorder()
        let presenter = FeedbackPresenter(displayID: { $0.x < 0 ? 71 : 43 }, makePanel: recorder.makePanel)
        for iteration in 1...2 {
            for x in [-400, 400] {
                presenter.present(.highlight(center: CGPoint(x: x, y: 160), preferences: .init()))
            }
            presenter.reset()
            XCTAssertEqual(recorder.panels.count, 2 * iteration)
            XCTAssertTrue(recorder.panels.allSatisfy { $0.dismissals == 1 })
        }
    }
}
