import AppKit

/// What a click on the Barkeeper icon does: which hidden items it shows and where.
struct IconClick: Equatable, Sendable {
    enum Action: String, CaseIterable, Identifiable, Sendable {
        case hidden, alwaysHidden, all, search, settings, nothing
        var id: String { rawValue }
        var title: String {
            switch self {
            case .hidden: "Hidden Items"
            case .alwaysHidden: "Always Hidden"
            case .all: "All Hidden"
            case .search: "Search Items"
            case .settings: "Open Settings"
            case .nothing: "Do Nothing"
            }
        }
        var showsItems: Bool { self == .hidden || self == .alwaysHidden || self == .all }
    }

    enum Place: String, CaseIterable, Identifiable, Sendable {
        /// Where the Barkeeper Bar page says.
        case automatic
        case menuBar, below
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: "Automatic"
            case .menuBar: "In the menu bar"
            case .below: "Below the menu bar"
            }
        }
    }

    /// Keys held during the click. Control-click opens the menu, and ⌘ is macOS's to move icons.
    enum Modifier: String, CaseIterable, Identifiable, Sendable {
        case option, shift, optionShift
        var id: String { rawValue }
        var key: String { "iconClick.\(rawValue)" }
        var title: String {
            switch self {
            case .option: "Option-click"
            case .shift: "Shift-click"
            case .optionShift: "Option-Shift-click"
            }
        }
        var symbol: String { self == .option ? "option" : self == .shift ? "shift" : "keyboard" }
        var standard: IconClick { self != .shift ? IconClick(action: .alwaysHidden, place: .automatic) : .plain }

        init?(_ flags: NSEvent.ModifierFlags) {
            switch (flags.contains(.option), flags.contains(.shift)) {
            case (true, true): self = .optionShift
            case (true, false): self = .option
            case (false, true): self = .shift
            case (false, false): return nil
            }
        }
    }

    var action: Action
    var place: Place

    static let plain = IconClick(action: .hidden, place: .automatic)

    // MARK: - Storage

    /// Settings up to 0.2.0, read while the new ones are not set. Old backups bring them too.
    static let legacyShiftKey = "shiftClickShowsAll"
    static let legacyOptionKey = "optionClickItems"

    static func load(from defaults: UserDefaults) -> [Modifier: IconClick] {
        let showsAll = IconClick(action: .all, place: .menuBar)
        return Dictionary(uniqueKeysWithValues: Modifier.allCases.map { modifier in
            if let saved = defaults.string(forKey: modifier.key).flatMap(IconClick.init(rawValue:)) { return (modifier, saved) }
            if modifier != .option, defaults.bool(forKey: legacyShiftKey) { return (modifier, showsAll) }
            // Without the ⇧ setting, ⌥⇧ was the same as ⌥.
            if modifier != .shift {
                let all = defaults.string(forKey: legacyOptionKey) == "allHidden"
                return (modifier, IconClick(action: all ? .all : .alwaysHidden, place: .automatic))
            }
            return (modifier, .plain)
        })
    }
}

extension IconClick: RawRepresentable {
    var rawValue: String { "\(action.rawValue).\(place.rawValue)" }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ".").map(String.init)
        guard parts.count == 2, let action = Action(rawValue: parts[0]), let place = Place(rawValue: parts[1]) else { return nil }
        self.init(action: action, place: place)
    }
}
