import AppKit

/// A keyboard shortcut that tells left and right modifiers apart.
struct Shortcut: Codable, Equatable {
    /// Device-dependent modifier bits (see `Modifier`).
    var modifiers: UInt64
    /// nil: the modifiers on their own.
    var key: Int64?
    var keyLabel = ""

    static let dictationDefault = Shortcut(modifiers: Modifier.rightCommand.rawValue)
    static let longRecordingDefault = Shortcut(modifiers: Modifier.rightCommand.rawValue, key: 125, keyLabel: "↓")

    static let pasteLastDefault = Shortcut(modifiers: Modifier.rightCommand.rawValue, key: 126, keyLabel: "↑")

    /// The NX_DEVICE…KEYMASK bits, in the order macOS lists modifiers.
    enum Modifier: UInt64, CaseIterable {
        case function = 0x80_0000
        case leftControl = 0x1, rightControl = 0x2000
        case leftOption = 0x20, rightOption = 0x40
        case leftShift = 0x2, rightShift = 0x4
        case leftCommand = 0x8, rightCommand = 0x10

        var name: String {
            switch self {
            case .function: "fn"
            case .leftControl: tr("Left ⌃")
            case .rightControl: tr("Right ⌃")
            case .leftOption: tr("Left ⌥")
            case .rightOption: tr("Right ⌥")
            case .leftShift: tr("Left ⇧")
            case .rightShift: tr("Right ⇧")
            case .leftCommand: tr("Left ⌘")
            case .rightCommand: tr("Right ⌘")
            }
        }
    }

    static func modifiers(in flags: UInt64) -> UInt64 {
        Modifier.allCases.reduce(0) { $0 | (flags & $1.rawValue) }
    }

    var label: String {
        var parts = Modifier.allCases.filter { modifiers & $0.rawValue != 0 }.map(\.name)
        if key != nil { parts.append(tr(keyLabel)) }
        return parts.joined(separator: " + ")
    }

    private static let functionKeys: [Int64: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
        79: "F18", 80: "F19", 90: "F20",
    ]

    /// A key needs ⌘, ⌥, ⌃ or fn with it (F-keys excepted), or it would swallow ordinary typing.
    var isUsable: Bool {
        guard let key else { return modifiers != 0 }
        let shift = Modifier.leftShift.rawValue | Modifier.rightShift.rawValue
        return modifiers & ~shift != 0 || Self.functionKeys[key] != nil
    }

    static func label(for event: NSEvent) -> String {
        let code = Int64(event.keyCode)
        let special: [Int64: String] = [
            36: "Return", 48: "Tab", 49: "Space", 51: "⌫", 53: "Esc", 76: "Enter", 117: "⌦",
            115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        return special[code] ?? functionKeys[code]
            ?? event.charactersIgnoringModifiers?.uppercased() ?? "Key \(code)"
    }
}
