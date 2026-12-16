import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Hashable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32

    private static let modifierKeys: [(flag: NSEvent.ModifierFlags, mask: UInt32, glyph: String)] = [
        (.control, UInt32(controlKey), "⌃"), (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"), (.command, UInt32(cmdKey), "⌘")
    ]

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        var mask: UInt32 = 0
        for key in Self.modifierKeys where flags.contains(key.flag) { mask |= key.mask }
        self.init(keyCode: UInt32(keyCode), modifiers: mask)
    }

    var isMenuShortcut: Bool {
        modifiers == UInt32(cmdKey) && (keyCode == kVK_ANSI_Q || keyCode == kVK_ANSI_Comma)
    }

    var isValid: Bool {
        let required = UInt32(controlKey | optionKey | cmdKey)
        guard !isMenuShortcut, modifiers & ~(required | UInt32(shiftKey)) == 0 else { return false }
        if Self.functionKeys.contains(Int(keyCode)) { return true }
        return modifiers & required != 0 && Self.keyNames[Int(keyCode)] != nil
    }

    var label: String {
        var prefix = ""
        for key in Self.modifierKeys where modifiers & key.mask != 0 { prefix += key.glyph }
        if let index = Self.functionKeys.firstIndex(of: Int(keyCode)) {
            return prefix + "F\(index + 1)"
        }
        return prefix + (Self.keyNames[Int(keyCode)] ?? "?")
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]

    // Physical key labels stay stable when the active input method changes.
    private static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8",
        kVK_ANSI_9: "9", kVK_ANSI_Grave: "`", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
        kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\",
        kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ISO_Section: "§", kVK_JIS_Yen: "¥", kVK_JIS_Underscore: "_",
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "空格", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Help: "Help",
        kVK_ANSI_Keypad0: "小键盘 0", kVK_ANSI_Keypad1: "小键盘 1", kVK_ANSI_Keypad2: "小键盘 2",
        kVK_ANSI_Keypad3: "小键盘 3", kVK_ANSI_Keypad4: "小键盘 4", kVK_ANSI_Keypad5: "小键盘 5",
        kVK_ANSI_Keypad6: "小键盘 6", kVK_ANSI_Keypad7: "小键盘 7", kVK_ANSI_Keypad8: "小键盘 8",
        kVK_ANSI_Keypad9: "小键盘 9", kVK_ANSI_KeypadDecimal: "小键盘 .", kVK_JIS_KeypadComma: "小键盘 ,",
        kVK_ANSI_KeypadMultiply: "小键盘 ×", kVK_ANSI_KeypadDivide: "小键盘 ÷", kVK_ANSI_KeypadPlus: "小键盘 +",
        kVK_ANSI_KeypadMinus: "小键盘 −", kVK_ANSI_KeypadEquals: "小键盘 =", kVK_ANSI_KeypadEnter: "⌤"
    ]
}

extension PointerAction {
    var defaultCombo: KeyCombo? {
        defaultKeyCode.map { KeyCombo(keyCode: $0, modifiers: UInt32(controlKey | cmdKey)) }
    }

    var defaultKeyCode: UInt32? {
        switch self {
        case .jump(1): UInt32(kVK_ANSI_1)
        case .jump(2): UInt32(kVK_ANSI_2)
        case .jump(3): UInt32(kVK_ANSI_3)
        case .jump: nil
        case .locate: UInt32(kVK_ANSI_0)
        case .goBack: UInt32(kVK_ANSI_Grave)
        }
    }
}
