import CoreGraphics
import XCTest

final class DisplayDirectionTests: XCTestCase {
    private let main = CGRect(x: 0, y: 0, width: 100, height: 100)

    func testStaggeredScreensPointHorizontallyEvenNearPortraitScreenTop() {
        let left = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let middle = CGRect(x: 1728, y: -294, width: 1920, height: 1080)
        let right = CGRect(x: 3648, y: -579, width: 1080, height: 1920)
        let frames = [right, left, middle]
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: 3900, y: 1300), in: frames),
                       [1: .right, 2: .right])
        XCTAssertEqual(DisplayDirection.guidance(at: CGPoint(x: 1900, y: -250), in: frames),
                       [0: .left, 1: .right])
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
