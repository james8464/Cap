import AppKit
import Carbon

struct CaptureShortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let key: String

    static let lastAnswer = Self(code: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey), key: "r")

    static func standard(for mode: CaptureMode) -> Self {
        let code: Int
        switch mode {
        case .pointer: code = kVK_ANSI_C
        case .region: code = kVK_ANSI_S
        case .window: code = kVK_ANSI_W
        case .display: code = kVK_ANSI_A
        }
        return Self(code: UInt32(code), modifiers: UInt32(controlKey | optionKey), key: mode.keyEquivalent)
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        let carbon = Self.flags.reduce(UInt32.zero) { count, item in
            flags.contains(item.cocoa) ? count | item.carbon : count
        }
        guard carbon & UInt32(controlKey | optionKey | cmdKey) != 0,
              let value = event.charactersIgnoringModifiers, value.count == 1,
              let character = value.lowercased().first, character.isASCII,
              character.isLetter || character.isNumber || character.isPunctuation else { return nil }
        code = UInt32(event.keyCode)
        modifiers = carbon
        key = String(character)
    }

    private init(code: UInt32, modifiers: UInt32, key: String) {
        self.code = code
        self.modifiers = modifiers
        self.key = key
    }

    var description: String {
        Self.flags.filter { modifiers & $0.carbon != 0 }.map(\.symbol).joined() + key.uppercased()
    }

    var menuModifiers: NSEvent.ModifierFlags {
        Self.flags.reduce(into: NSEvent.ModifierFlags()) { flags, item in
            if modifiers & item.carbon != 0 { flags.insert(item.cocoa) }
        }
    }

    private static let flags: [(carbon: UInt32, cocoa: NSEvent.ModifierFlags, symbol: String)] = [
        (UInt32(controlKey), .control, "⌃"),
        (UInt32(optionKey), .option, "⌥"),
        (UInt32(shiftKey), .shift, "⇧"),
        (UInt32(cmdKey), .command, "⌘")
    ]
}
