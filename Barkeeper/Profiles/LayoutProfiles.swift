import AppKit

/// A named menu bar arrangement.
struct LayoutProfile: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    /// Nil until the bar was read once with this profile active.
    var layout: SavedLayout?
    /// Used automatically while a display with this name is connected.
    var displayName: String?
}

/// Every profile and the rules that pick the active one.
struct ProfileBook: Codable, Equatable, Sendable {
    private(set) var profiles: [LayoutProfile]
    private(set) var activeID: UUID
    /// Set while a Focus chose the profile: the one to go back to when it ends.
    private(set) var beforeFocusID: UUID?

    init(first: LayoutProfile) {
        profiles = [first]
        activeID = first.id
    }

    /// False for data that breaks the rules the rest of the code relies on (an edited backup).
    var isValid: Bool {
        let ids = Set(profiles.map(\.id))
        return ids.count == profiles.count && ids.contains(activeID) && (beforeFocusID.map(ids.contains) ?? true)
    }

    var active: LayoutProfile {
        get { profiles.first { $0.id == activeID } ?? profiles[0] }
        set { if let i = profiles.firstIndex(where: { $0.id == activeID }) { profiles[i] = newValue } }
    }

    /// Picked by hand: also ends whatever a Focus had chosen.
    mutating func select(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeID = id
        beforeFocusID = nil
    }

    /// Adds a copy of the active arrangement and selects it.
    mutating func add(name: String) {
        let profile = LayoutProfile(name: name, layout: active.layout)
        profiles.append(profile)
        select(profile.id)
    }

    /// The last profile can't be removed.
    mutating func remove(_ id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        if beforeFocusID == id { beforeFocusID = nil }
        if activeID == id { activeID = beforeFocusID ?? fallback.id; beforeFocusID = nil }
    }

    /// By id, because the active profile can change while a move is under way.
    mutating func setLayout(_ layout: SavedLayout?, for id: UUID) {
        if let i = profiles.firstIndex(where: { $0.id == id }) { profiles[i].layout = layout }
    }

    /// A display belongs to one profile.
    mutating func setDisplay(_ name: String?, for id: UUID) {
        for i in profiles.indices {
            if profiles[i].id == id { profiles[i].displayName = name } else if name != nil, profiles[i].displayName == name { profiles[i].displayName = nil }
        }
    }

    /// The profile of a connected display, or, when the active one's display is gone, the first
    /// profile without a display. Otherwise the choice stands.
    mutating func displaysChanged(_ connected: Set<String>) {
        let base = beforeFocusID.flatMap { id in profiles.first { $0.id == id } } ?? active
        var next = base
        if let match = profiles.first(where: { $0.displayName.map(connected.contains) ?? false }) {
            next = match
        } else if base.displayName != nil {
            next = fallback
        }
        if beforeFocusID != nil { beforeFocusID = next.id } else { activeID = next.id }
    }

    /// A Focus with a profile started (`id`) or ended (nil).
    mutating func focusChanged(to id: UUID?) {
        if let id {
            guard profiles.contains(where: { $0.id == id }) else { return }
            if beforeFocusID == nil { beforeFocusID = activeID }
            activeID = id
        } else if let previous = beforeFocusID {
            activeID = previous
            beforeFocusID = nil
        }
    }

    private var fallback: LayoutProfile { profiles.first { $0.displayName == nil } ?? profiles[0] }
}

/// Keeps the profiles and tells when another one becomes active.
@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var book: ProfileBook {
        didSet {
            guard book != oldValue else { return }
            if let data = try? JSONEncoder().encode(book) { defaults.set(data, forKey: Self.key) }
            if book.activeID != oldValue.activeID {
                Log.menuBar.info("Profile: \(self.book.active.name, privacy: .public)")
                onSwitch?()
            }
        }
    }
    /// Another profile became active: the menu bar has to be arranged again.
    var onSwitch: (() -> Void)?
    private var connected: Set<String> = []
    private let defaults: UserDefaults
    private var lastArrangedID: UUID

    /// The profile the bar was last arranged for. After a switch it stays behind until the items move,
    /// which waits for a drag to end.
    var arrangedID: UUID { book.profiles.contains { $0.id == lastArrangedID } ? lastArrangedID : book.activeID }
    func barArranged(for id: UUID) { lastArrangedID = id }

    nonisolated static let key = "layoutProfiles"

    init(defaults: UserDefaults = .standard) {
        let book = Self.load(from: defaults) ?? ProfileBook(first: LayoutProfile(name: L("Default"), layout: SavedLayout.loadLegacy()))
        self.defaults = defaults
        self.book = book
        lastArrangedID = book.activeID
    }

    nonisolated static func load(from defaults: UserDefaults = .standard) -> ProfileBook? {
        guard let data = defaults.data(forKey: key),
              let book = try? JSONDecoder().decode(ProfileBook.self, from: data), book.isValid else { return nil }
        return book
    }

    func select(_ id: UUID) { book.select(id) }
    func add(name: String) { book.add(name: name) }
    func remove(_ id: UUID) { book.remove(id) }
    func rename(_ name: String) { book.active.name = name }
    func setLayout(_ layout: SavedLayout?, for id: UUID) { book.setLayout(layout, for: id) }
    func focusChanged(to id: UUID?) { book.focusChanged(to: id) }

    func setDisplay(_ name: String?) {
        book.setDisplay(name, for: book.activeID)
    }

    /// Applies the display rules when the set of displays really changed, so a profile picked by hand
    /// survives a resolution change.
    func displaysChanged() {
        let now = Set(NSScreen.screens.map(\.localizedName))
        guard now != connected else { return }
        connected = now
        book.displaysChanged(now)
    }
}
