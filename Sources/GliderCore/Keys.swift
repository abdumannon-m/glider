import Foundation

/// A key press with modifiers, parsed from text such as "cmd+shift+t" or "return".
public struct KeyCombo: Equatable, Sendable {
    public var keyCode: UInt16
    public var command = false
    public var shift = false
    public var option = false
    public var control = false

    public init(keyCode: UInt16, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.keyCode = keyCode; self.command = command; self.shift = shift; self.option = option; self.control = control
    }

    public enum ParseError: Error, Equatable { case empty, unknownKey(String), onlyModifiers }

    /// Virtual key codes for a US keyboard layout.
    static let named: [String: UInt16] = [
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "forwarddelete": 117, "home": 115, "end": 119,
        "pageup": 116, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
        "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
        "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
    ]

    public static func parse(_ text: String) throws -> KeyCombo {
        let parts = text.lowercased().replacingOccurrences(of: " ", with: "")
            .split(separator: "+", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty else { throw ParseError.empty }
        var combo = KeyCombo(keyCode: 0)
        var key: UInt16?
        for part in parts {
            switch part {
            case "cmd", "command", "meta", "super": combo.command = true
            case "shift": combo.shift = true
            case "opt", "option", "alt": combo.option = true
            case "ctrl", "control": combo.control = true
            default:
                guard let code = named[part] else { throw ParseError.unknownKey(part) }
                key = code
            }
        }
        guard let key else { throw ParseError.onlyModifiers }
        combo.keyCode = key
        return combo
    }

    public var isReturn: Bool { keyCode == 36 }
    public var isDelete: Bool { keyCode == 51 || keyCode == 117 }
}
