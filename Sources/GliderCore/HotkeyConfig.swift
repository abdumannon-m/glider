import Foundation

/// Persisted global shortcut configuration supporting both Toggle and Push-to-Talk triggers.
public struct HotkeyConfig: Equatable, Codable, Sendable {
    // Carbon modifier flags (matches HIToolbox Events.h constants so GliderCore stays AppKit/Carbon-free).
    public static let cmdMask: UInt32 = 256       // cmdKey
    public static let shiftMask: UInt32 = 512     // shiftKey
    public static let optionMask: UInt32 = 2048   // optionKey
    public static let controlMask: UInt32 = 4096  // controlKey

    public static let spaceKeyCode: UInt32 = 49

    public var keyCode: UInt32
    public var modifiers: UInt32
    public var isPushToTalk: Bool

    public init(
        keyCode: UInt32 = HotkeyConfig.spaceKeyCode,
        modifiers: UInt32 = HotkeyConfig.controlMask | HotkeyConfig.optionMask,
        isPushToTalk: Bool = false
    ) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.isPushToTalk = isPushToTalk
    }

    public static let defaultToggle = HotkeyConfig(
        keyCode: spaceKeyCode, modifiers: controlMask | optionMask, isPushToTalk: false)

    public static let presets: [(name: String, config: HotkeyConfig)] = [
        ("⌃⌥Space (Default)", HotkeyConfig(keyCode: spaceKeyCode, modifiers: controlMask | optionMask, isPushToTalk: false)),
        ("⌃Space", HotkeyConfig(keyCode: spaceKeyCode, modifiers: controlMask, isPushToTalk: false)),
        ("⌃⇧Space", HotkeyConfig(keyCode: spaceKeyCode, modifiers: controlMask | shiftMask, isPushToTalk: false)),
        ("⌥Space", HotkeyConfig(keyCode: spaceKeyCode, modifiers: optionMask, isPushToTalk: false)),
        ("⌘⇧Space", HotkeyConfig(keyCode: spaceKeyCode, modifiers: cmdMask | shiftMask, isPushToTalk: false)),
    ]

    public var displayString: String {
        var s = ""
        if (modifiers & Self.controlMask) != 0 { s += "⌃" }
        if (modifiers & Self.optionMask) != 0 { s += "⌥" }
        if (modifiers & Self.shiftMask) != 0 { s += "⇧" }
        if (modifiers & Self.cmdMask) != 0 { s += "⌘" }
        s += Self.keyName(for: keyCode)
        return s
    }

    public static func keyName(for code: UInt32) -> String {
        switch code {
        case 49: return "Space"
        case 36: return "Return"
        case 48: return "Tab"
        case 53: return "Esc"
        case 0: return "A"
        case 11: return "B"
        case 8: return "C"
        case 2: return "D"
        case 14: return "E"
        case 3: return "F"
        case 5: return "G"
        case 4: return "H"
        case 34: return "I"
        case 38: return "J"
        case 40: return "K"
        case 37: return "L"
        case 46: return "M"
        case 45: return "N"
        case 31: return "O"
        case 35: return "P"
        case 12: return "Q"
        case 15: return "R"
        case 1: return "S"
        case 17: return "T"
        case 32: return "U"
        case 9: return "V"
        case 13: return "W"
        case 7: return "X"
        case 16: return "Y"
        case 6: return "Z"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 29: return "0"
        default: return "Key\(code)"
        }
    }

    public var isValid: Bool {
        modifiers != 0
    }
}
