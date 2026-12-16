import CoreGraphics
import Foundation
import XCTest

final class PointerActionTests: XCTestCase {
    private let left = UUID(), middle = UUID(), right = UUID()
    private var actions = PointerActions()
    private var cursor = CGPoint(x: -200, y: 100)
    private var reads = 0
    private var moves: [CGPoint] = []
    private var moveSucceeds = true
    private var landing: CGPoint?

    private func screen(
        _ id: CGDirectDisplayID, _ uuid: UUID?, x: CGFloat, width: CGFloat = 1000
    ) -> DisplaySnapshot {
        DisplaySnapshot(id: id, uuid: uuid, name: "Monitor",
                        bounds: CGRect(x: x, y: 0, width: width, height: 800), scale: 1)
    }

    private var original: [DisplaySnapshot] {
        [screen(1, left, x: -1000), screen(2, middle, x: 0), screen(3, right, x: 1000)]
    }

    private func send(_ action: PointerAction, on screens: [DisplaySnapshot]? = nil) -> PointerResult {
        var bindings = DisplayBindings()
        bindings.reconcile(with: original)
        let layout = DisplayLayout(displays: screens ?? original, bindings: bindings, primaryHeight: 800)
        return actions.perform(action, in: layout, read: {
            self.reads += 1
            return self.cursor
        }, move: { point in
            self.moves.append(point)
            guard self.moveSucceeds else { return false }
            self.cursor = self.landing ?? point
            return true
        })
    }

    func testNewSessionCannotReturnToPreviousSessionsJumpOrigin() {
        XCTAssertTrue(send(.jump(3)).moved)
        XCTAssertNotNil(actions.returnPoint)
        let landing = cursor
        actions = PointerActions()
        XCTAssertEqual(send(.goBack).failure, .noReturnPoint)
        XCTAssertEqual(cursor, landing)
        XCTAssertEqual(moves, [landing])
    }

    func testRepeatedJumpManualMovementAndLocatePreserveSingleReturnPoint() {
        let start = cursor
        let center = CGPoint(x: 1500, y: 400)
        XCTAssertEqual(send(.jump(3)).point, center)
        XCTAssertEqual(actions.returnPoint, DisplayLocation(uuid: left, offset: CGPoint(x: 800, y: 100)))
        XCTAssertEqual(send(.jump(3)).point, center)

        cursor = CGPoint(x: 123, y: 456)
        let previousReads = reads
        XCTAssertEqual(send(.locate).point, CGPoint(x: 123, y: 456))
        XCTAssertEqual(reads, previousReads + 1)
        XCTAssertEqual(moves, [center])

        XCTAssertEqual(send(.goBack).point, start)
        XCTAssertNil(actions.returnPoint)
        XCTAssertEqual(send(.goBack).failure, .noReturnPoint)
        XCTAssertEqual(moves, [center, start])
    }

    func testManualCrossingAndAlreadyCenteredJumpDoNotCreateHistory() {
        cursor = CGPoint(x: 500, y: 400)
        XCTAssertEqual(send(.goBack).failure, .noReturnPoint)
        XCTAssertEqual(send(.jump(2)).point, CGPoint(x: 500, y: 400))
        XCTAssertNil(actions.returnPoint)
        XCTAssertTrue(moves.isEmpty)
    }

    func testSecondSuccessfulJumpReplacesFirstEvenWhenRecenteringOnSameScreen() {
        XCTAssertNotNil(send(.jump(2)).point)
        let secondStart = CGPoint(x: 1750, y: 220)
        cursor = secondStart
        XCTAssertEqual(send(.jump(3)).point, CGPoint(x: 1500, y: 400))
        XCTAssertEqual(send(.goBack).point, secondStart)
        XCTAssertEqual(send(.goBack).failure, .noReturnPoint)
    }

    func testMoveAndReadbackFailuresPreserveHistoryWithoutRetrying() {
        let start = cursor
        XCTAssertNotNil(send(.jump(2)).point)
        let saved = actions.returnPoint
        for action in [PointerAction.jump(3), .goBack] {
            let previousMoves = moves.count
            moveSucceeds = false
            XCTAssertEqual(send(action).failure, .moveFailed)
            XCTAssertEqual(actions.returnPoint, saved)

            moveSucceeds = true
            landing = CGPoint(x: 490, y: 400)
            let result = send(action)
            XCTAssertEqual(result.failure, .unconfirmed)
            XCTAssertNil(result.point)
            XCTAssertEqual(actions.returnPoint, saved)
            XCTAssertEqual(moves.count, previousMoves + 2)
        }
        landing = nil
        XCTAssertEqual(send(.goBack).point, start)
    }

    func testInvalidSourceOrDestinationDoesNotMoveOrOverwriteHistory() {
        XCTAssertNotNil(send(.jump(2)).point)
        let saved = actions.returnPoint
        XCTAssertEqual(send(.jump(4)).failure, .unassigned)
        XCTAssertEqual(send(.jump(3), on: [original[0], original[1]]).failure, .offline)
        let ambiguous = original + [screen(4, right, x: 2000)]
        XCTAssertEqual(send(.jump(3), on: ambiguous).failure, .unknownIdentity)
        let unidentified = [screen(2, nil, x: 0), original[2]]
        XCTAssertEqual(send(.jump(3), on: unidentified).failure, .unknownIdentity)
        cursor = CGPoint(x: 500, y: -10)
        XCTAssertEqual(send(.jump(3)).failure, .outOfBounds)
        XCTAssertEqual(send(.goBack).failure, .unconfirmed)
        XCTAssertEqual(moves.count, 1)
        XCTAssertEqual(actions.returnPoint, saved)
    }

    func testOfflineAndShrunkenOriginAllowRetryAfterRearrangement() {
        XCTAssertNotNil(send(.jump(2)).point)
        let remaining = [original[1], original[2]]
        XCTAssertEqual(send(.goBack, on: remaining).failure, .offline)
        let smaller = remaining + [screen(4, left, x: -600, width: 600)]
        XCTAssertEqual(send(.goBack, on: smaller).failure, .outOfBounds)
        XCTAssertEqual(moves.count, 1)
        let reordered = remaining + [screen(5, left, x: 2000)]
        XCTAssertEqual(send(.goBack, on: reordered).point, CGPoint(x: 2800, y: 100))
        XCTAssertNil(actions.returnPoint)
    }

    func testReturnAcceptsSystemTruncationAndConsumesOnlyOneRecord() {
        cursor = CGPoint(x: 230.9375, y: 125.75)
        let originalPoint = cursor
        XCTAssertTrue(send(.jump(3)).moved)
        landing = CGPoint(x: 230, y: 125)
        let result = send(.goBack)
        XCTAssertEqual(moves.last, originalPoint)
        XCTAssertEqual(result.point, landing)
        XCTAssertTrue(result.moved)
        XCTAssertNil(actions.returnPoint)
        XCTAssertEqual(send(.goBack).failure, .noReturnPoint)
    }

    func testTruncationIntoAnotherScreenCannotConsumeReturnPoint() {
        cursor = CGPoint(x: -0.875, y: 10)
        XCTAssertTrue(send(.jump(3)).moved)
        landing = CGPoint(x: 0, y: 10)
        XCTAssertEqual(send(.goBack).failure, .unconfirmed)
        XCTAssertNotNil(actions.returnPoint)
        landing = CGPoint(x: -1, y: 10)
        XCTAssertEqual(send(.goBack).point, landing)
        XCTAssertNil(actions.returnPoint)
    }

    func testHalfPointNearAnIntegerTargetIsNotAlreadyThere() {
        cursor = CGPoint(x: 500.5, y: 400)
        let start = cursor
        XCTAssertTrue(send(.jump(2)).moved)
        XCTAssertEqual(cursor, CGPoint(x: 500, y: 400))
        landing = cursor
        XCTAssertEqual(send(.goBack).failure, .unconfirmed)
        XCTAssertNotNil(actions.returnPoint)
        landing = nil
        XCTAssertEqual(send(.goBack).point, start)
        XCTAssertNil(actions.returnPoint)
    }

    func testLocateWorksWhileLayoutIsChangingAndFailedReturnCanRetry() {
        let start = cursor
        XCTAssertNotNil(send(.jump(2)).point)
        let saved = actions.returnPoint
        let locate = actions.perform(.locate, in: nil, read: { self.cursor }, move: { _ in
            XCTFail("Locate must not move the pointer")
            return false
        })
        XCTAssertEqual(locate.point, cursor)
        let blocked = actions.perform(.goBack, in: nil, read: { XCTFail(); return .zero },
                                      move: { _ in XCTFail(); return false })
        XCTAssertEqual(blocked.failure, .layoutUnavailable)
        XCTAssertEqual(actions.returnPoint, saved)
        XCTAssertEqual(send(.goBack).point, start)
    }

    func testReturningToExactOriginConsumesRecordWithoutMoving() {
        let start = cursor
        XCTAssertNotNil(send(.jump(3)).point)
        cursor = start
        XCTAssertEqual(send(.goBack), PointerResult(point: start))
        XCTAssertNil(actions.returnPoint)
        XCTAssertEqual(moves.count, 1)
    }

    func testRoundedCenterReportsActualLandingAndKeepsOriginalHistoryOnRepeat() {
        let start = cursor
        let screens = [original[0], original[1], screen(3, right, x: 1000, width: 1001)]
        let rounded = CGPoint(x: 1500, y: 400)
        landing = rounded
        XCTAssertEqual(send(.jump(3), on: screens).point, rounded)
        XCTAssertEqual(send(.jump(3), on: screens).point, rounded)
        XCTAssertEqual(moves, [CGPoint(x: 1500.5, y: 400)])
        landing = nil
        XCTAssertEqual(send(.goBack, on: screens).point, start)
    }
}
