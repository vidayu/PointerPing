import AppKit
import XCTest

// Exercise the real panel and its layer tree without placing a window on the desktop.
final class OffscreenPanel: FeedbackPanel {
    private(set) var dismissals = 0

    var activePulse: CALayer? {
        contentView?.layer?.sublayers?.first { $0.animation(forKey: "ping") != nil }
    }

    override func showOverlay(_ panel: OverlayPanel) {}

    override func dismiss() {
        dismissals += 1
        super.dismiss()
    }
}

final class FeedbackPanelTests: XCTestCase {
    @MainActor
    func testCurrentLayoutPlacesOneHintOnEachOtherExtendedScreen() async throws {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { throw XCTSkip("No screen available") }
        let ids = try screens.map {
            try XCTUnwrap($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber).uint32Value
        }
        let mirrored = ids.contains { CGDisplayIsInMirrorSet($0) != 0 }
        for target in screens {
            let point = CGPoint(x: target.frame.midX, y: target.frame.midY)
            let hints = DirectionHint.current(at: point)
            XCTAssertEqual(hints.count, mirrored ? 0 : screens.count - 1)
            for screen in screens {
                let onScreen = hints.filter { screen.visibleFrame.contains($0.frame) }
                XCTAssertEqual(onScreen.count, mirrored || screen === target ? 0 : 1)
            }
        }
    }

    @MainActor
    func testArrowsPointOutwardInsideVisibleFrameAndStayPassive() async throws {
        let area = CGRect(x: -1760, y: -390, width: 1728, height: 1050)
        let preferences = HighlightPreferences(automatic: false, color: .purple, duration: 1.2)
        for direction in DisplayDirection.allCases {
            let hint = try XCTUnwrap(DirectionHint(direction: direction, visibleFrame: area))
            let panel = DirectionPanel(hint: hint, preferences: preferences)
            XCTAssertTrue(area.contains(panel.frame))
            XCTAssertTrue(panel.ignoresMouseEvents)
            XCTAssertFalse(panel.canBecomeKey)
            XCTAssertFalse(panel.canBecomeMain)
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
            XCTAssertTrue(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
            let vector = direction.unitOffset
            XCTAssertEqual(panel.frame.midX, area.midX + vector.x * (area.width / 2 - 62), accuracy: 1)
            XCTAssertEqual(panel.frame.midY, area.midY + vector.y * (area.height / 2 - 62), accuracy: 1)
            let badge = try XCTUnwrap(panel.contentView?.layer?.sublayers?.first)
            XCTAssertEqual(badge.animation(forKey: "direction")?.duration, preferences.duration)
            let arrow = try XCTUnwrap(badge.sublayers?.first as? CAShapeLayer)
            let tip = CGPoint(x: 1, y: 0).applying(arrow.affineTransform())
            let length = hypot(vector.x, vector.y)
            XCTAssertEqual(tip.x, vector.x / length, accuracy: 0.0001)
            XCTAssertEqual(tip.y, vector.y / length, accuracy: 0.0001)
        }
        XCTAssertNil(DirectionHint(direction: .up, visibleFrame: .zero))
    }

    @MainActor
    func testNewFeedbackAndInterruptionsRemoveEveryArrow() async throws {
        let panel = OffscreenPanel()
        let area = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let left = try XCTUnwrap(DirectionHint(direction: .right, visibleFrame: area))
        let right = try XCTUnwrap(DirectionHint(direction: .left, visibleFrame: area.offsetBy(dx: 3200, dy: 0)))
        let highlight = PointerFeedback.highlight(center: CGPoint(x: 2510, y: 220), preferences: .init())
        for next: PointerFeedback in [.none, .notice("原屏未连接"), highlight] {
            panel.present(highlight, directions: [left, right])
            XCTAssertEqual(panel.directionPanels.map(\.frame), [left.frame, right.frame])
            panel.present(next)
            XCTAssertTrue(panel.directionPanels.isEmpty)
        }
        panel.present(highlight, directions: [left, right])
        panel.dismiss()
        XCTAssertTrue(panel.directionPanels.isEmpty)
    }

    @MainActor
    func testOnlyLatestHighlightDismissesAfterItsOwnDuration() async throws {
        let panel = OffscreenPanel()
        let fast = HighlightPreferences(duration: 0.4)
        let slow = HighlightPreferences(duration: 1.2, style: .corners)
        let hint = try XCTUnwrap(DirectionHint(direction: .right,
                                               visibleFrame: CGRect(x: -1600, y: 0, width: 1600, height: 900)))
        panel.present(.highlight(center: .zero, preferences: fast), directions: [hint])
        await Task.yield()
        panel.present(.highlight(center: CGPoint(x: 240, y: 180), preferences: slow), directions: [hint])
        let pulse = try XCTUnwrap(panel.activePulse)
        let stroke = try XCTUnwrap(pulse.sublayers?.first)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(panel.dismissals, 0)
        XCTAssertEqual(panel.directionPanels.count, 1)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(panel.dismissals, 1)
        XCTAssertTrue(panel.directionPanels.isEmpty)
        XCTAssertNil(panel.activePulse)
        XCTAssertEqual(pulse.opacity, 0)
        XCTAssertNil(stroke.animation(forKey: "contract"))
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
    func testClassicReplacesDefaultHighlightAtExactEdgePoint() async throws {
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        panel.present(.highlight(center: CGPoint(x: 200, y: 160), preferences: HighlightPreferences()))
        let pulse = try XCTUnwrap(panel.activePulse)
        XCTAssertEqual(pulse.animation(forKey: "ping")?.duration, 0.6)
        let center = CGPoint(x: -0.5, y: 1.25)
        let settings = HighlightPreferences(color: .orange, duration: 1.2, style: .classic)
        panel.present(.highlight(center: center, preferences: settings))
        XCTAssertEqual(pulse.animationKeys(), ["ping"])
        XCTAssertEqual(pulse.animation(forKey: "ping")?.duration, 1.2)
        XCTAssertEqual(pulse.position.x + panel.frame.minX, center.x)
        XCTAssertEqual(pulse.position.y + panel.frame.minY, center.y)
        let strokes = try XCTUnwrap(pulse.sublayers as? [CAShapeLayer])
        XCTAssertEqual(strokes.count, 3)
        XCTAssertEqual(strokes.last?.strokeColor, NSColor.systemOrange.cgColor)
        let animation = try XCTUnwrap(pulse.animation(forKey: "ping") as? CAAnimationGroup)
        let grow = try XCTUnwrap(animation.animations?.first as? CABasicAnimation)
        XCTAssertEqual(grow.keyPath, "transform.scale")
        XCTAssertEqual(grow.fromValue as? Double, 0.26)
        XCTAssertEqual(grow.toValue as? Int, 1)
        panel.present(.none)
        XCTAssertTrue(pulse.animationKeys()?.isEmpty ?? true)
        XCTAssertEqual(pulse.opacity, 0)
        XCTAssertTrue(strokes.allSatisfy { $0.superlayer === pulse && ($0.animationKeys()?.isEmpty ?? true) })
    }

    @MainActor
    func testCachedStrokesPickUpColorDurationAndDisplayScale() async throws {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let highlight = HighlightAnimation(diameter: 160)
        let pulse = highlight.layer
        for style in HighlightStyle.allCases {
            highlight.play(.init(style: style), at: .zero, scale: 1)
            let original = try XCTUnwrap(pulse.sublayers as? [CAShapeLayer])
            XCTAssertTrue(original.allSatisfy { $0.contentsScale == 1 })
            highlight.stop()
            XCTAssertTrue(original.allSatisfy { $0.animation(forKey: "contract") == nil })

            let updated = HighlightPreferences(color: .green, duration: 1.2, style: style)
            let point = CGPoint(x: 80.5, y: 79.75)
            highlight.play(updated, at: point, scale: 2)
            let strokes = try XCTUnwrap(pulse.sublayers as? [CAShapeLayer])
            XCTAssertTrue(strokes.elementsEqual(original, by: { $0 === $1 }))
            XCTAssertTrue(strokes.allSatisfy { $0.contentsScale == 2 })
            XCTAssertEqual(pulse.position, point)
            XCTAssertEqual(pulse.animation(forKey: "ping")?.duration, updated.duration)
            let accent = try XCTUnwrap(strokes.last)
            XCTAssertEqual(accent.strokeColor, NSColor.systemGreen.cgColor)
            if style == .classic {
                XCTAssertEqual(strokes.map(\.lineWidth), [9, 7, 5])
                XCTAssertEqual(strokes.first?.strokeColor, NSColor.black.withAlphaComponent(0.6).cgColor)
                XCTAssertEqual(strokes.dropFirst().first?.strokeColor, NSColor.white.cgColor)
            } else {
                XCTAssertEqual(accent.animation(forKey: "contract")?.duration, updated.duration * 0.8)
            }
            if style == .focusRing {
                XCTAssertEqual(accent.fillColor, NSColor.systemGreen.withAlphaComponent(0.07).cgColor)
                XCTAssertEqual(accent.shadowColor, NSColor.systemGreen.cgColor)
            }
            highlight.stop()
        }
    }

    @MainActor
    func testChangingStylesReusesOnlyTheSelectedStrokesAndCancelsOldMotion() async throws {
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        var cached: [HighlightStyle: [CAShapeLayer]] = [:]
        var previous: [CAShapeLayer] = []
        for style in HighlightStyle.allCases + HighlightStyle.allCases {
            panel.present(.highlight(center: .zero, preferences: .init(style: style)))
            let pulse = try XCTUnwrap(panel.activePulse)
            let strokes = try XCTUnwrap(pulse.sublayers as? [CAShapeLayer])
            XCTAssertEqual(strokes.count, style == .classic ? 3 : 1)
            XCTAssertTrue(previous.allSatisfy { $0.superlayer == nil && $0.animation(forKey: "contract") == nil })
            if let original = cached[style] {
                XCTAssertTrue(strokes.elementsEqual(original, by: { $0 === $1 }))
            }
            cached[style] = strokes
            previous = strokes
        }
    }

    @MainActor
    func testInwardEffectsStayCenteredAndReplaceAllPreviousStrokes() async throws {
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        let center = CGPoint(x: -512.5, y: 112.25)
        panel.present(.highlight(center: center, preferences: HighlightPreferences(style: .classic)))
        let pulse = try XCTUnwrap(panel.activePulse)
        for style in [HighlightStyle.corners, .focusRing] {
            let settings = HighlightPreferences(color: .purple, duration: 0.4, style: style)
            panel.present(.highlight(center: center, preferences: settings))
            XCTAssertEqual(pulse.sublayers?.count, 1)
            XCTAssertEqual(pulse.animationKeys(), ["ping"])
            let fade = try XCTUnwrap(pulse.animation(forKey: "ping") as? CAKeyframeAnimation)
            XCTAssertEqual(fade.duration, settings.duration)
            XCTAssertEqual(fade.values as? [Int], [0, 1, 1, 0])
            let shape = try XCTUnwrap(pulse.sublayers?.first as? CAShapeLayer)
            XCTAssertEqual(shape.strokeColor, NSColor.systemPurple.cgColor)
            let motion = try XCTUnwrap(shape.animation(forKey: "contract") as? CABasicAnimation)
            XCTAssertEqual(motion.keyPath, "path")
            let start = try XCTUnwrap(motion.fromValue) as! CGPath
            let end = try XCTUnwrap(shape.path)
            XCTAssertGreaterThan(start.boundingBoxOfPath.width, end.boundingBoxOfPath.width)
            for path in [start, end] {
                let box = path.boundingBoxOfPath
                XCTAssertEqual(box.midX, pulse.bounds.midX)
                XCTAssertEqual(box.midY, pulse.bounds.midY)
                XCTAssertEqual(box.width, box.height)
                var parts = 0
                path.applyWithBlock { if $0.pointee.type == .moveToPoint { parts += 1 } }
                XCTAssertEqual(parts, style == .corners ? 4 : 1)
            }
            XCTAssertEqual(shape.fillColor == nil, style == .corners)
            XCTAssertEqual(pulse.position.x + panel.frame.minX, center.x)
            XCTAssertEqual(pulse.position.y + panel.frame.minY, center.y)
        }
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
    func testNoticeReplacesHighlightAndStaysInsideVisibleScreen() async throws {
        guard let screen = NSScreen.screens.first else { throw XCTSkip("No screen available") }
        let panel = OffscreenPanel()
        defer { panel.dismiss() }
        let edge = CGPoint(x: screen.frame.minX + 1, y: screen.frame.maxY - 1)
        let ring = PointerFeedback.highlight(center: edge, preferences: HighlightPreferences())
        panel.present(ring)
        let canvas = try XCTUnwrap(panel.contentView)
        let pulse = try XCTUnwrap(panel.activePulse)
        let stroke = try XCTUnwrap(pulse.sublayers?.first)
        panel.present(.notice("暂无可返回的位置"), pointer: edge)
        XCTAssertNil(pulse.animation(forKey: "ping"))
        XCTAssertEqual(pulse.opacity, 0)
        XCTAssertNil(stroke.animation(forKey: "contract"))
        XCTAssertTrue(screen.visibleFrame.contains(panel.frame))
        let notice = try XCTUnwrap(canvas.subviews.first { !$0.isHidden })
        let label = try XCTUnwrap(notice.subviews.compactMap { $0 as? NSTextField }.first)
        XCTAssertEqual(label.stringValue, "暂无可返回的位置")
        XCTAssertNotNil(notice.layer?.animation(forKey: "notice"))
        panel.present(ring)
        XCTAssertTrue(notice.isHidden)
        XCTAssertNil(notice.layer?.animation(forKey: "notice"))
        XCTAssertNotNil(pulse.animation(forKey: "ping"))
        XCTAssertTrue(pulse.sublayers?.first === stroke)
        XCTAssertNotNil(stroke.animation(forKey: "contract"))
    }
}
