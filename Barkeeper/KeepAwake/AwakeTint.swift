import AppKit

/// Color of the Barkeeper icon while Keep Awake is on.
enum AwakeTint: String, CaseIterable, Identifiable, Sendable {
    case honey, leaf, sky, lavender, poppy, none
    var id: String { rawValue }

    var title: String {
        switch self {
        case .honey: "Honey"
        case .leaf: "Leaf"
        case .sky: "Sky"
        case .lavender: "Lavender"
        case .poppy: "Poppy"
        case .none: "No color"
        }
    }

    /// Nil leaves the icon as macOS draws it.
    var color: NSColor? {
        switch self {
        case .honey: Self.rgb(0xE9A820)
        case .leaf: Self.rgb(0x5FA85B)
        case .sky: Self.rgb(0x3E9BC9)
        case .lavender: Self.rgb(0x9A7FD1)
        case .poppy: Self.rgb(0xD9573F)
        case .none: nil
        }
    }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
