import AppKit
import XCTest

// Exercise the real panel and its layer tree without placing a window on the desktop.
private final class OffscreenPanel: FeedbackPanel {
    private(set) var dismissals = 0

    override func orderFrontRegardless() {}

    override func dismiss() {
        dismissals += 1
        super.dismiss()
    }
}

final class FeedbackPanelTests: XCTestCase {
    @MainActor
    func testOnlyLatestRingDismissesAfterItsOwnDuration() async throws {
        let panel = OffscreenPanel()
        let fast = HighlightPreferences(duration: 0.4)
        let slow = HighlightPreferences(duration: 1.2)
        panel.present(.ring(center: .zero, preferences: fast))
        await Task.yield()
        panel.present(.ring(center: CGPoint(x: 240, y: 180), preferences: slow))
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(panel.dismissals, 0)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(panel.dismissals, 1)
    }

    @MainActor
    func testOverlayCannotTakeFocusOrMouseEvents() async {
        let panel = OffscreenPanel()
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary,
                                                          .canJoinAllApplications, .ignoresCycle]))
        XCTAssertEqual(panel.level, .statusBar)
    }

    @MainActor
    func testNewRingReplacesOldAnimationAtExactEdgePoint() async throws {
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        panel.present(.ring(center: CGPoint(x: 200, y: 160), preferences: HighlightPreferences()))
        let canvas = try XCTUnwrap(panel.contentView?.layer)
        let pulse = try XCTUnwrap(canvas.sublayers?.first { $0.animation(forKey: "ping") != nil })
        XCTAssertEqual(pulse.animation(forKey: "ping")?.duration, 0.6)
        let center = CGPoint(x: -0.5, y: 1.25)
        let settings = HighlightPreferences(color: .orange, duration: 1.2)
        panel.present(.ring(center: center, preferences: settings))
        XCTAssertEqual(pulse.animationKeys(), ["ping"])
        XCTAssertEqual(pulse.animation(forKey: "ping")?.duration, 1.2)
        XCTAssertEqual(pulse.position.x + panel.frame.minX, center.x)
        XCTAssertEqual(pulse.position.y + panel.frame.minY, center.y)
        let strokes = try XCTUnwrap(pulse.sublayers as? [CAShapeLayer])
        XCTAssertEqual(strokes.count, 3)
        XCTAssertEqual(strokes.last?.strokeColor, NSColor.systemOrange.cgColor)
        panel.present(.none)
        XCTAssertTrue(pulse.animationKeys()?.isEmpty ?? true)
    }

    @MainActor
    func testNoticesFollowTriggerScreenAndFitChangingText() async throws {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { throw XCTSkip("No screen available") }
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        for screen in screens {
            let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
            for reason: PointerFailure in [.noReturnPoint, .offline, .outOfBounds, .unconfirmed,
                                            .unknownIdentity, .moveFailed, .layoutUnavailable] {
                let message = PointerAction.goBack.message(for: PointerResult(failure: reason))
                panel.present(.notice(message), pointer: point)
                XCTAssertTrue(screen.visibleFrame.contains(panel.frame))
                XCTAssertEqual(panel.frame.midX, screen.visibleFrame.midX, accuracy: 1)
                let view = try XCTUnwrap(panel.contentView?.subviews.first { !$0.isHidden })
                let label = try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextField }.first)
                XCTAssertEqual(label.stringValue, message)
                XCTAssertTrue(view.bounds.contains(label.frame))
                XCTAssertGreaterThanOrEqual(label.frame.width, label.intrinsicContentSize.width)
            }
        }
    }

    @MainActor
    func testNoticeReplacesRingAndStaysInsideVisibleScreen() async throws {
        guard let screen = NSScreen.screens.first else { throw XCTSkip("No screen available") }
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        let edge = CGPoint(x: screen.frame.minX + 1, y: screen.frame.maxY - 1)
        let ring = PointerFeedback.ring(center: edge, preferences: HighlightPreferences())
        panel.present(ring)
        let canvas = try XCTUnwrap(panel.contentView)
        let pulse = try XCTUnwrap(canvas.layer?.sublayers?.first { $0.animation(forKey: "ping") != nil })
        panel.present(.notice("暂无可返回的位置"), pointer: edge)
        XCTAssertNil(pulse.animation(forKey: "ping"))
        XCTAssertTrue(screen.visibleFrame.contains(panel.frame))
        let notice = try XCTUnwrap(canvas.subviews.first { !$0.isHidden })
        let label = try XCTUnwrap(notice.subviews.compactMap { $0 as? NSTextField }.first)
        XCTAssertEqual(label.stringValue, "暂无可返回的位置")
        XCTAssertNotNil(notice.layer?.animation(forKey: "notice"))
        panel.present(ring)
        XCTAssertTrue(notice.isHidden)
        XCTAssertNil(notice.layer?.animation(forKey: "notice"))
        XCTAssertNotNil(pulse.animation(forKey: "ping"))
    }
}
