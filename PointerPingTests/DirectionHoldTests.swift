import AppKit
import QuartzCore
import XCTest

final class DirectionHoldTests: XCTestCase {
    @MainActor
    private func guide(_ pace: HighlightPace) throws -> (DirectionPanel, CALayer) {
        let hint = try XCTUnwrap(DirectionHint(direction: .right,
                                               visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                               target: CGPoint(x: 2100, y: 230)))
        let panel = DirectionPanel(hint: hint, preferences: .init(duration: pace.rawValue),
                                   awaitingRelease: true)
        return (panel, try XCTUnwrap(panel.contentView?.layer?.sublayers?.first))
    }

    @MainActor
    func testPendingGuideHasNoAutomaticExitOrLoop() async throws {
        for pace in HighlightPace.allCases {
            let (panel, group) = try guide(pace)
            defer { panel.dismiss() }
            let entrance = try XCTUnwrap(group.animation(forKey: "direction") as? CABasicAnimation)
            XCTAssertEqual(entrance.keyPath, "opacity")
            XCTAssertEqual(entrance.fromValue as? Int, 0)
            XCTAssertEqual(entrance.toValue as? Int, 1)
            XCTAssertEqual(entrance.repeatCount, 0)
            XCTAssertTrue(entrance.isRemovedOnCompletion)
            XCTAssertEqual(entrance.duration, pace.duration(for: .locate) * 0.5 * 0.11, accuracy: 0.000_001)
            // At 210, 290, 300 and 350 ms the entrance has finished. The model
            // keeps both the edge light and chevron visible until release.
            XCTAssertLessThan(entrance.duration, 0.210)
            XCTAssertEqual(group.animationKeys(), ["direction"])
            XCTAssertEqual(group.opacity, 1)
            XCTAssertEqual(group.sublayers?.count, 2)
        }
    }

    @MainActor
    func testTapKeepsOriginalDeadlineAndOnlyCompressesLateExit() async throws {
        for pace in HighlightPace.allCases {
            let deadline = pace.duration(for: .locate) * 0.5
            for elapsed in [0.020, 0.210, 0.290, 0.299] {
                let (panel, group) = try guide(pace)
                defer { panel.dismiss() }
                let before = group.convertTime(CACurrentMediaTime(), from: nil)
                panel.finishTap(elapsed: elapsed)
                let after = group.convertTime(CACurrentMediaTime(), from: nil)
                let fade = try XCTUnwrap(group.animation(forKey: "direction") as? CAKeyframeAnimation)
                XCTAssertGreaterThanOrEqual(fade.beginTime, before - elapsed)
                XCTAssertLessThanOrEqual(fade.beginTime, after - elapsed)
                XCTAssertEqual(fade.duration, deadline, accuracy: 0.000_001)
                let exitStart = try XCTUnwrap(fade.keyTimes?[2]).doubleValue * fade.duration
                XCTAssertEqual(exitStart, max(elapsed, deadline * 0.6), accuracy: 0.000_001)
                XCTAssertEqual(group.opacity, 0)
            }
        }
    }

    @MainActor
    func testHeldReleaseFadesInPlaceAndDismissClearsBothPhases() async throws {
        for release in [false, true] {
            let (panel, group) = try guide(.short)
            let frame = panel.frame
            let arrow = try XCTUnwrap(group.sublayers?.last)
            let transform = arrow.affineTransform()
            if release {
                panel.fadeOut(duration: 0.1)
                let fade = try XCTUnwrap(group.animation(forKey: "direction") as? CABasicAnimation)
                XCTAssertEqual(fade.fromValue as? Int, 1)
                XCTAssertEqual(fade.toValue as? Int, 0)
                XCTAssertEqual(fade.duration, 0.1, accuracy: 0.000_001)
                XCTAssertEqual(group.opacity, 0)
                XCTAssertEqual(panel.frame, frame)
                XCTAssertTrue(group.sublayers?.last === arrow)
                XCTAssertEqual(arrow.affineTransform(), transform)
            }
            panel.dismiss()
            panel.dismiss()
            XCTAssertEqual(group.opacity, 0)
            XCTAssertTrue(group.animationKeys()?.isEmpty ?? true)
            XCTAssertFalse(panel.isVisible)
        }
    }
}
