import Foundation

/// Typed access to Barkeeper's UserDefaults.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    /// What a click on empty menu bar space or a scroll/swipe in the menu bar does.
    enum BarAction: String, CaseIterable, Identifiable, Sendable {
        case none, toggleHidden, showHidden, hideHidden, desktopLeft, desktopRight, missionControl, appExpose, showDesktop
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: "Do Nothing"
            case .toggleHidden: "Show / Hide Hidden Items"
            case .showHidden: "Show Hidden Items"
            case .hideHidden: "Hide Hidden Items"
            case .desktopLeft: "Desktop on the Left"
            case .desktopRight: "Desktop on the Right"
            case .missionControl: "Mission Control"
            case .appExpose: "App Exposé"
            case .showDesktop: "Show Desktop"
            }
        }
        /// Picker groups: hidden items, desktops, Mission Control.
        var startsGroup: Bool { self == .toggleHidden || self == .desktopLeft || self == .missionControl }
    }

    /// Mouse buttons that can run an action on empty menu bar space.
    enum ClickButton: String, CaseIterable, Identifiable, Sendable {
        case left, right, middle
        var id: String { rawValue }
        var title: String {
            switch self {
            case .left: "Left Click"
            case .right: "Right Click"
            case .middle: "Middle Click"
            }
        }
        var defaultAction: BarAction { self == .left ? .toggleHidden : .none }
        var key: String { "clickAction.\(rawValue)" }
    }

    enum ScrollDirection: String, CaseIterable, Identifiable, Sendable {
        case up, down, left, right
        var id: String { rawValue }
        var title: String {
            switch self {
            case .up: "Scroll Up"
            case .down: "Scroll Down"
            case .left: "Scroll Left"
            case .right: "Scroll Right"
            }
        }
        var symbol: String { "arrow.\(rawValue)" }
        var defaultAction: BarAction {
            switch self {
            case .up: .hideHidden
            case .down: .showHidden
            case .left: .desktopLeft
            case .right: .desktopRight
            }
        }
        var key: String { "scrollAction.\(rawValue)" }
    }

    @Published var scrollActions: [ScrollDirection: BarAction] {
        didSet { for (d, a) in scrollActions { defaults.set(a.rawValue, forKey: d.key) } }
    }
    @Published var clickActions: [ClickButton: BarAction] {
        didSet { for (b, a) in clickActions { defaults.set(a.rawValue, forKey: b.key) } }
    }

    /// Global shortcuts by `ShortcutAction.id`.
    @Published private(set) var shortcuts: [String: KeyCombo] {
        didSet { if let data = try? JSONEncoder().encode(shortcuts) { defaults.set(data, forKey: Keys.shortcuts) } }
    }

    /// A combination belongs to one action: assigning it takes it from any other.
    func setShortcut(_ combo: KeyCombo?, for action: ShortcutAction) {
        var next = shortcuts.filter { $0.value != combo }
        next[action.id] = combo
        shortcuts = next
    }

    /// What a click on the Barkeeper icon does with keys held.
    @Published var iconClicks: [IconClick.Modifier: IconClick] {
        didSet { for (m, c) in iconClicks { defaults.set(c.rawValue, forKey: m.key) } }
    }
    @Published var autoRehide: Bool { didSet { defaults.set(autoRehide, forKey: Keys.autoRehide) } }
    @Published var useBarkeeperBar: Bool { didSet { defaults.set(useBarkeeperBar, forKey: Keys.useBarkeeperBar) } }
    @Published var barOnlyOnNotch: Bool { didSet { defaults.set(barOnlyOnNotch, forKey: Keys.barOnlyOnNotch) } }
    @Published var showItemsToRight: Bool { didSet { defaults.set(showItemsToRight, forKey: Keys.showItemsToRight) } }
    @Published var revealOnHover: Bool { didSet { defaults.set(revealOnHover, forKey: Keys.revealOnHover) } }
    @Published var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) } }
    @Published var autoOrganize: Bool { didSet { defaults.set(autoOrganize, forKey: Keys.autoOrganize) } }
    /// Hidden items shown for a moment when their icon changes.
    @Published var watchedItems: Set<ItemIdentity> {
        didSet { if let data = try? JSONEncoder().encode(watchedItems) { defaults.set(data, forKey: Keys.watchedItems) } }
    }
    @Published var iconSymbol: String { didSet { defaults.set(iconSymbol, forKey: Keys.iconSymbol) } }

    /// Keep Awake also keeps the screen on.
    @Published var awakeKeepsDisplayOn: Bool { didSet { defaults.set(awakeKeepsDisplayOn, forKey: Keys.awakeKeepsDisplayOn) } }
    /// Icon color while Keep Awake is on.
    @Published var awakeTint: AwakeTint { didSet { defaults.set(awakeTint.rawValue, forKey: Keys.awakeTint) } }
    /// Keep Awake also works with the lid closed. Changed through `LidGuard`, which asks for permission.
    @Published var awakeWithLidClosed: Bool { didSet { defaults.set(awakeWithLidClosed, forKey: Keys.awakeWithLidClosed) } }
    /// Network speeds in bits per second instead of bytes.
    @Published var networkInBits: Bool { didSet { defaults.set(networkInBits, forKey: Keys.networkInBits) } }

    private enum Keys {
        static let autoRehide = "autoRehide"
        static let useBarkeeperBar = "useBarkeeperBar"
        static let barOnlyOnNotch = "barOnlyOnNotch"
        static let showItemsToRight = "showItemsToRight"
        /// Replaced by per-button / per-direction actions; read once to migrate.
        static let legacyRevealOnEmptyClick = "revealOnEmptyClick"
        static let legacyScrollEnabled = "scrollEnabled"
        static let revealOnHover = "revealOnHover"
        static let hoverDelay = "hoverDelay"
        static let iconSymbol = "iconSymbol"
        static let shortcuts = "shortcuts"
        static let autoOrganize = "autoOrganize"
        static let watchedItems = "watchedItems"
        static let awakeKeepsDisplayOn = "awakeKeepsDisplayOn"
        static let awakeTint = "awakeTint"
        static let awakeWithLidClosed = "awakeWithLidClosed"
        static let networkInBits = "networkInBits"
    }

    /// Every current key, for backups.
    nonisolated static var allKeys: [String] {
        [IconClick.legacyShiftKey, IconClick.legacyOptionKey, Keys.autoRehide, Keys.useBarkeeperBar, Keys.barOnlyOnNotch,
         Keys.showItemsToRight, Keys.revealOnHover, Keys.hoverDelay, Keys.iconSymbol, Keys.shortcuts, Keys.autoOrganize,
         Keys.watchedItems, Keys.awakeKeepsDisplayOn, Keys.awakeTint,
         Keys.awakeWithLidClosed, Keys.networkInBits] + ScrollDirection.allCases.map(\.key) + ClickButton.allCases.map(\.key)
            + IconClick.Modifier.allCases.map(\.key)
    }

    private init() {
        Self.migrateLegacyToggles(defaults)
        defaults.register(defaults: [
            Keys.autoRehide: true,
            Keys.useBarkeeperBar: false,
            Keys.barOnlyOnNotch: false,
            Keys.showItemsToRight: true,
            Keys.revealOnHover: false,
            Keys.hoverDelay: 0.2,
            Keys.iconSymbol: "custom.bee",
            Keys.awakeKeepsDisplayOn: true,
        ])
        iconClicks = IconClick.load(from: defaults)
        awakeKeepsDisplayOn = defaults.bool(forKey: Keys.awakeKeepsDisplayOn)
        awakeWithLidClosed = defaults.bool(forKey: Keys.awakeWithLidClosed)
        networkInBits = defaults.bool(forKey: Keys.networkInBits)
        awakeTint = defaults.string(forKey: Keys.awakeTint).flatMap(AwakeTint.init(rawValue:)) ?? .honey
        autoRehide = defaults.bool(forKey: Keys.autoRehide)
        useBarkeeperBar = defaults.bool(forKey: Keys.useBarkeeperBar)
        barOnlyOnNotch = defaults.bool(forKey: Keys.barOnlyOnNotch)
        showItemsToRight = defaults.bool(forKey: Keys.showItemsToRight)
        let store = defaults
        scrollActions = Dictionary(uniqueKeysWithValues: ScrollDirection.allCases.map { d in
            (d, store.string(forKey: d.key).flatMap(BarAction.init(rawValue:)) ?? d.defaultAction)
        })
        clickActions = Dictionary(uniqueKeysWithValues: ClickButton.allCases.map { b in
            (b, store.string(forKey: b.key).flatMap(BarAction.init(rawValue:)) ?? b.defaultAction)
        })
        autoOrganize = defaults.bool(forKey: Keys.autoOrganize)
        watchedItems = defaults.data(forKey: Keys.watchedItems).flatMap { try? JSONDecoder().decode(Set<ItemIdentity>.self, from: $0) } ?? []
        shortcuts = defaults.data(forKey: Keys.shortcuts).flatMap { try? JSONDecoder().decode([String: KeyCombo].self, from: $0) }
            ?? [ShortcutAction.search.id: KeyCombo(keyCode: 11, modifiers: 0x1900)] // ⌃⌥⌘B
        revealOnHover = defaults.bool(forKey: Keys.revealOnHover)
        hoverDelay = defaults.double(forKey: Keys.hoverDelay)
        iconSymbol = defaults.string(forKey: Keys.iconSymbol) ?? "custom.bee"
    }

    /// The old on/off switches for click and scroll become "Do Nothing" actions.
    private static func migrateLegacyToggles(_ defaults: UserDefaults) {
        if defaults.object(forKey: Keys.legacyRevealOnEmptyClick) != nil {
            if !defaults.bool(forKey: Keys.legacyRevealOnEmptyClick) {
                defaults.set(BarAction.none.rawValue, forKey: ClickButton.left.key)
            }
            defaults.removeObject(forKey: Keys.legacyRevealOnEmptyClick)
        }
        if defaults.object(forKey: Keys.legacyScrollEnabled) != nil {
            if !defaults.bool(forKey: Keys.legacyScrollEnabled) {
                for d in ScrollDirection.allCases { defaults.set(BarAction.none.rawValue, forKey: d.key) }
            }
            defaults.removeObject(forKey: Keys.legacyScrollEnabled)
        }
    }
}
