import Carbon.HIToolbox
import XCTest

final class GlobalHotKeysTests: XCTestCase {
    func testDefaultShortcutsMatchPhysicalKeys() {
        let actions: [PointerAction] = [.jump(1), .jump(2), .jump(3), .locate, .goBack]
        XCTAssertEqual(PointerAction.defaults, actions)
        XCTAssertEqual(actions.map(\.shortcut), ["⌃⌘1", "⌃⌘2", "⌃⌘3", "⌃⌘0", "⌃⌘`"])
        let codes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_0, kVK_ANSI_Grave]
        XCTAssertEqual(actions.compactMap(\.defaultKeyCode), codes.map { UInt32($0) })
        XCTAssertNil(PointerAction.jump(4).defaultKeyCode)
    }

    @MainActor
    func testHoldingAKeyFiresOnceUntilRelease() async {
        let keys = GlobalHotKeys()
        for action in PointerAction.defaults {
            XCTAssertTrue(keys.shouldTrigger(action, isDown: true))
            XCTAssertFalse(keys.shouldTrigger(action, isDown: true))
            XCTAssertFalse(keys.shouldTrigger(action, isDown: false))
            XCTAssertTrue(keys.shouldTrigger(action, isDown: true))
        }
    }

    @MainActor
    func testReleasingOneKeyDoesNotRearmAnother() async {
        let keys = GlobalHotKeys()
        XCTAssertTrue(keys.shouldTrigger(.jump(2), isDown: true))
        XCTAssertTrue(keys.shouldTrigger(.locate, isDown: true))
        XCTAssertFalse(keys.shouldTrigger(.locate, isDown: false))
        XCTAssertFalse(keys.shouldTrigger(.jump(2), isDown: true))
        XCTAssertTrue(keys.shouldTrigger(.locate, isDown: true))
    }

    @MainActor
    func testSleepResetAndStopRecoverFromMissingRelease() async {
        let keys = GlobalHotKeys()
        XCTAssertTrue(keys.shouldTrigger(.goBack, isDown: true))
        XCTAssertTrue(keys.shouldTrigger(.jump(3), isDown: true))
        keys.resetPressedKeys()
        XCTAssertTrue(keys.shouldTrigger(.goBack, isDown: true))
        XCTAssertTrue(keys.shouldTrigger(.jump(3), isDown: true))
        keys.stop()
        XCTAssertTrue(keys.shouldTrigger(.goBack, isDown: true))
    }
}
