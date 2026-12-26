import AppKit
import Carbon.HIToolbox

/// A key with modifiers, stored by virtual key code so it stays on the same physical key.
struct KeyCombo: Codable, Hashable, Sendable {
    let keyCode: UInt32
    /// Carbon modifier bits (`cmdKey`, `optionKey`, …).
    let modifiers: UInt32

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Nil when the combination could not work as a global shortcut: without ⌘, ⌥ or ⌃ it would
    /// swallow ordinary typing. Function keys are fine alone.
    init?(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        var carbon = 0
        if flags.contains(.command) { carbon |= cmdKey }
        if flags.contains(.option) { carbon |= optionKey }
        if flags.contains(.control) { carbon |= controlKey }
        guard carbon != 0 || Self.functionKeys[Int(keyCode)] != nil else { return nil }
        if flags.contains(.shift) { carbon |= shiftKey }
        self.init(keyCode: UInt32(keyCode), modifiers: UInt32(carbon))
    }

    /// As shown in menus, e.g. `⌃⌥⌘B`.
    @MainActor
    var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + keyName
    }

    @MainActor
    private var keyName: String {
        let code = Int(keyCode)
        return Self.functionKeys[code] ?? Self.specialKeys[code] ?? Self.character(for: UInt16(keyCode)) ?? "Key \(keyCode)"
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20",
    ]

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
    ]

    /// The character the key types on the current keyboard layout.
    @MainActor
    private static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode, UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys,
                           characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length).uppercased()
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : text
    }
}

/// What a global shortcut does.
enum ShortcutAction: Hashable, Sendable {
    case search, toggleHidden, showAlwaysHidden
    case openGroup(UUID)

    static let fixed: [ShortcutAction] = [.search, .toggleHidden, .showAlwaysHidden]

    /// Key in the saved shortcuts.
    var id: String {
        switch self {
        case .search: "search"
        case .toggleHidden: "toggleHidden"
        case .showAlwaysHidden: "showAlwaysHidden"
        case .openGroup(let id): "group.\(id.uuidString)"
        }
    }
}
