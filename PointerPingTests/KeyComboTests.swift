import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest

final class KeyComboTests: XCTestCase {
    func testLocateUsesCAndRecognizesThePreviousNumberRowShortcut() {
        let current = KeyCombo(keyCode: UInt16(kVK_ANSI_C), flags: [.control, .command])
        let previous = KeyCombo(keyCode: UInt16(kVK_ANSI_0), flags: [.control, .command])
        XCTAssertEqual(PointerAction.locate.defaultCombo, current)
        XCTAssertEqual(KeyCombo.legacyLocate, previous)
        XCTAssertEqual(previous.label, "⌃⌘0")
        XCTAssertEqual(Preferences.legacy.shortcuts[.locate], previous)
    }

    func testRecordedFlagsNormalizeToCarbonAndRoundTrip() throws {
        let recorded = KeyCombo(keyCode: UInt16(kVK_ANSI_K),
                                flags: [.capsLock, .command, .option, .shift, .control, .numericPad, .function])
        let expected = KeyCombo(keyCode: UInt32(kVK_ANSI_K),
                                modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
        XCTAssertEqual(Set([recorded, expected]).count, 1)
        XCTAssertEqual(recorded.label, "⌃⌥⇧⌘K")
        let data = try JSONEncoder().encode(recorded)
        XCTAssertEqual(try JSONDecoder().decode(KeyCombo.self, from: data), expected)
        XCTAssertTrue(recorded.isValid)
    }

    func testPlainTypingCancelModifiersAndUnknownCodesAreInvalid() {
        let letter = UInt16(kVK_ANSI_A)
        XCTAssertFalse(KeyCombo(keyCode: letter, flags: []).isValid)
        XCTAssertFalse(KeyCombo(keyCode: letter, flags: [.shift, .capsLock]).isValid)
        for code in [kVK_Escape, kVK_CapsLock, kVK_Function, kVK_Control, kVK_Option,
                     kVK_Command, kVK_Shift, kVK_RightControl, kVK_RightOption,
                     kVK_RightCommand, kVK_RightShift] {
            XCTAssertFalse(KeyCombo(keyCode: UInt16(code), flags: .command).isValid)
        }
        XCTAssertFalse(KeyCombo(keyCode: UInt32.max, modifiers: UInt32(controlKey)).isValid)
        XCTAssertFalse(KeyCombo(keyCode: UInt32(letter), modifiers: UInt32.max).isValid)
    }

    func testFunctionKeysAndModifiedSpecialKeys() {
        let keys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                    kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        for (index, code) in keys.enumerated() {
            let key = KeyCombo(keyCode: UInt16(code), flags: .function)
            XCTAssertTrue(key.isValid)
            XCTAssertEqual(key.label, "F\(index + 1)")
        }
        let arrow = KeyCombo(keyCode: UInt16(kVK_LeftArrow), flags: [.numericPad, .option])
        XCTAssertTrue(arrow.isValid)
        XCTAssertEqual(arrow.label, "⌥←")
        XCTAssertEqual(KeyCombo(keyCode: UInt16(kVK_ANSI_Slash), flags: .control).label, "⌃/")
    }

    func testKeypadAndNumberRowRemainDistinct() {
        let row = KeyCombo(keyCode: UInt16(kVK_ANSI_1), flags: [.control, .command])
        let pad = KeyCombo(keyCode: UInt16(kVK_ANSI_Keypad1), flags: [.control, .command, .numericPad])
        XCTAssertEqual(row, PointerAction.jump(1).defaultCombo)
        XCTAssertTrue(pad.isValid)
        XCTAssertNotEqual(pad, row)
        XCTAssertNotEqual(pad.label, row.label)
        XCTAssertNotNil(row.menuShortcut)
        XCTAssertNil(pad.menuShortcut)
        XCTAssertNil(KeyCombo(keyCode: UInt16(kVK_ANSI_KeypadEnter), flags: .command).menuShortcut)
    }

    func testMenuShortcutsUseConfiguredModifiersAndNativeKeys() throws {
        let actions = (1...9).map(PointerAction.jump) + [.locate, .goBack]
        for (action, key) in zip(actions, "123456789c`") {
            let shortcut = try XCTUnwrap(action.defaultCombo?.menuShortcut)
            XCTAssertEqual(shortcut.key.character, key)
            XCTAssertEqual(shortcut.modifiers, [.control, .command])
        }
        let pairs: [(Int, KeyEquivalent)] = [
            (kVK_ANSI_K, "k"), (kVK_ANSI_Slash, "/"), (kVK_LeftArrow, .leftArrow),
            (kVK_Space, .space), (kVK_ForwardDelete, .deleteForward), (kVK_PageDown, .pageDown)
        ]
        for (code, key) in pairs {
            let combo = KeyCombo(keyCode: UInt16(code), flags: [.option, .command, .shift])
            let shortcut = try XCTUnwrap(combo.menuShortcut)
            XCTAssertEqual(shortcut.key, key)
            XCTAssertEqual(shortcut.modifiers, [.option, .command, .shift])
        }
        let f20 = try XCTUnwrap(KeyCombo(keyCode: UInt16(kVK_F20), flags: .function).menuShortcut)
        XCTAssertEqual(f20.key.character, Character(NSEvent.SpecialKey.f20.unicodeScalar))
        XCTAssertTrue(f20.modifiers.isEmpty)
        XCTAssertNil(KeyCombo(keyCode: UInt16(kVK_ANSI_Q), flags: .command).menuShortcut)
    }
}
