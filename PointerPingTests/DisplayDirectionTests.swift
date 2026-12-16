import AppKit
import XCTest

final class DisplayDirectionTests: XCTestCase {
    private let main = CGRect(x: 0, y: 0, width: 100, height: 100)

    func testStaggeredScreensRetainLeftAndRightEdgesEvenNearPortraitScreenTop() {
        let left = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let middle = CGRect(x: 1728, y: -294, width: 1920, height: 1080)
        let right = CGRect(x: 3648, y: -579, width: 1080, height: 1920)
        let frames = [right, left, middle]
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: 3900, y: 1300), in: frames),
                       [1: .right, 2: .right])
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: 1900, y: -250), in: frames),
                       [0: .left, 1: .right])
    }

    func testPortraitTargetChangesBothAngleAndPositionAlongTheRightEdge() throws {
        let source = CGRect(x: -1600, y: -450, width: 1600, height: 900)
        let portrait = CGRect(x: 0, y: -960, width: 1080, height: 1920)
        for y: CGFloat in [-300, 0, 300] {
            let target = CGPoint(x: 400, y: y)
            let direction = try XCTUnwrap(DisplayDirection.guidance(at: target, in: [source, portrait])[0])
            let hint = try XCTUnwrap(DirectionHint(direction: direction, visibleFrame: source, target: target))
            XCTAssertEqual(hint.frame.maxX, source.maxX)
            XCTAssertEqual(hint.frame.midY, y * 2 / 3, accuracy: 0.5)
            XCTAssertEqual(hint.angle, atan2(y, 1200), accuracy: 0.0001)
        }
        // A steep projection must not jump to the top of the landscape display.
        let corner = try XCTUnwrap(DirectionHint(direction: .right, visibleFrame: source,
                                                 target: CGPoint(x: 1, y: 900)))
        XCTAssertEqual(corner.outward, CGPoint(x: 1, y: 0))
        XCTAssertEqual(corner.frame.maxX, source.maxX)
        XCTAssertEqual(corner.frame.maxY, source.maxY)
        XCTAssertTrue(source.contains(corner.frame))
    }

    func testVerticalAndDiagonalProjectionUsesTheVisibleEdge() throws {
        let area = CGRect(x: 60, y: 20, width: 1200, height: 800)
        let below = try XCTUnwrap(DirectionHint(direction: .down, visibleFrame: area,
                                                target: CGPoint(x: 260, y: -380)))
        XCTAssertEqual(below.frame.minY, area.minY)
        XCTAssertEqual(below.frame.midX, 460, accuracy: 0.5)
        XCTAssertEqual(below.angle, atan2(CGFloat(-800), -400), accuracy: 0.0001)

        let high = try XCTUnwrap(DirectionHint(direction: .upLeft, visibleFrame: area,
                                               target: CGPoint(x: -50, y: 1800)))
        let far = try XCTUnwrap(DirectionHint(direction: .upLeft, visibleFrame: area,
                                              target: CGPoint(x: -1800, y: 880)))
        XCTAssertEqual(high.frame.maxY, area.maxY)
        XCTAssertEqual(high.outward, CGPoint(x: 0, y: 1))
        XCTAssertEqual(far.frame.minX, area.minX)
        XCTAssertEqual(far.outward, CGPoint(x: -1, y: 0))
        XCTAssertTrue(area.contains(high.frame))
        XCTAssertTrue(area.contains(far.frame))
    }

    func testHintRejectsInvalidOrContradictoryTargets() {
        for point in [CGPoint(x: CGFloat.nan, y: 5), CGPoint(x: 110, y: CGFloat.infinity),
                      CGPoint(x: 50, y: 50), CGPoint(x: -10, y: 50)] {
            XCTAssertNil(DirectionHint(direction: .right, visibleFrame: main, target: point))
        }
        let narrow = CGRect(x: 0, y: 0, width: 60, height: 1200)
        XCTAssertNil(DirectionHint(direction: .right, visibleFrame: narrow, target: CGPoint(x: 500, y: 30)))
    }

    @MainActor
    func testEdgeGlowTapersInwardAndChevronRotatesIndependently() async throws {
        let area = CGRect(x: -1600, y: -450, width: 1600, height: 900)
        let hint = try XCTUnwrap(DirectionHint(direction: .right, visibleFrame: area,
                                               target: CGPoint(x: 400, y: 300)))
        let panel = DirectionPanel(hint: hint, preferences: .init(color: .orange))
        let group = try XCTUnwrap(panel.contentView?.layer?.sublayers?.first)
        XCTAssertEqual(group.opacity, 0)
        XCTAssertEqual(group.animation(forKey: "direction")?.duration, 0.5)
        let glow = try XCTUnwrap(group.sublayers?.first as? CAGradientLayer)
        XCTAssertEqual(glow.startPoint, CGPoint(x: 1, y: 0.5))
        XCTAssertEqual(glow.endPoint, CGPoint(x: 0, y: 0.5))
        let colors = try XCTUnwrap(glow.colors as? [CGColor])
        XCTAssertTrue(colors.contains(NSColor.systemOrange.cgColor))
        XCTAssertEqual(colors.last?.alpha, 0)
        let mask = try XCTUnwrap(glow.mask as? CAGradientLayer)
        let taper = try XCTUnwrap(mask.colors as? [CGColor])
        XCTAssertEqual(taper.first?.alpha, 0)
        XCTAssertEqual(taper.last?.alpha, 0)
        let arrow = try XCTUnwrap(group.sublayers?.last as? CAShapeLayer)
        let tip = CGPoint(x: 1, y: 0).applying(arrow.affineTransform())
        XCTAssertEqual(tip.y / tip.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(arrow.strokeColor, NSColor.white.cgColor)
        XCTAssertGreaterThan(arrow.shadowOpacity, 0)
    }

    func testAllEightDirectionsPointTowardPointerScreen() {
        let frames = [
            main.offsetBy(dx: -100, dy: 100), main.offsetBy(dx: 0, dy: 100),
            main.offsetBy(dx: 100, dy: 100), main.offsetBy(dx: -100, dy: 0),
            main, main.offsetBy(dx: 100, dy: 0),
            main.offsetBy(dx: -100, dy: -100), main.offsetBy(dx: 0, dy: -100),
            main.offsetBy(dx: 100, dy: -100)
        ]
        let result = DisplayDirection.guidance(at: CGPoint(x: 50, y: 50), in: frames)
        XCTAssertEqual(result, [0: .downRight, 1: .down, 2: .downLeft, 3: .right,
                                5: .left, 6: .upRight, 7: .up, 8: .upLeft])
    }

    func testSharedEdgesBelongToRightOrLowerDisplayInAppKitCoordinates() {
        let frames = [main, main.offsetBy(dx: -100, dy: 0), main.offsetBy(dx: 0, dy: 100)]
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: 0, y: 100), in: frames),
                       [1: .right, 2: .down])
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: -0.5, y: 100), in: frames),
                       [0: .left, 2: .downLeft])
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: 0, y: 100.5), in: frames),
                       [0: .up, 1: .upRight])
    }

    func testSingleScreenAndPointsOutsideDesktopHaveNoGuidance() {
        let frames = [main, main.offsetBy(dx: 150, dy: 0)]
        XCTAssertTrue(DisplayDirection.guidance(at: CGPoint(x: 1, y: 1), in: [main]).isEmpty)
        for point in [CGPoint.zero, CGPoint(x: 125, y: 50), CGPoint(x: CGFloat.nan, y: 5)] {
            XCTAssertTrue(DisplayDirection.guidance(at: point, in: frames).isEmpty)
        }
    }

    func testInvalidOrOverlappingPeersSuppressAllGuidance() {
        let peer = main.offsetBy(dx: 100, dy: 0)
        for invalid in [peer, peer.offsetBy(dx: 50, dy: -50), .zero,
                        CGRect(x: 300, y: 0, width: -10, height: 20),
                        CGRect(x: 300, y: 0, width: CGFloat.infinity, height: 20)] {
            XCTAssertTrue(DisplayDirection.guidance(at: CGPoint(x: 1, y: 1),
                                                    in: [main, peer, invalid]).isEmpty)
        }
    }
}
