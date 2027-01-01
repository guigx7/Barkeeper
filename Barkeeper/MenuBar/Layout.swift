import AppKit

/// The user's desired menu bar arrangement: item identities per section, left → right.
struct SavedLayout: Codable, Equatable, Sendable {
    var sections: [MenuBarSection: [ItemIdentity]] = [:]

    subscript(section: MenuBarSection) -> [ItemIdentity] {
        get { sections[section] ?? [] }
        set { sections[section] = newValue }
    }

    func section(of identity: ItemIdentity) -> MenuBarSection? {
        MenuBarSection.allCases.first { self[$0].contains(identity) }
    }

    /// This layout with `older`'s items that are not in it (apps not running now) kept in their old
    /// section, right after the item that preceded them there (or at the start).
    func keepingAbsent(from older: SavedLayout) -> SavedLayout {
        var result = self
        let present = Set(MenuBarSection.allCases.flatMap { self[$0] })
        for section in MenuBarSection.allCases {
            var list = result[section]
            var previous: ItemIdentity?
            for id in older[section] {
                if !present.contains(id), !list.contains(id) {
                    let at = previous.flatMap { list.firstIndex(of: $0).map { $0 + 1 } } ?? 0
                    list.insert(id, at: at)
                }
                previous = id
            }
            result[section] = list
        }
        return result
    }

    /// This layout with other apps' items in Shown or out of it. Items that already are where they
    /// should be stay in place.
    func settingVisible(_ visible: Set<ItemIdentity>, among items: Set<ItemIdentity>) -> SavedLayout {
        var result = self
        let hide = self[.shown].filter { items.contains($0) && !visible.contains($0) }
        let show = (self[.alwaysHidden] + self[.hidden]).filter { items.contains($0) && visible.contains($0) }
        result[.shown] = show + self[.shown].filter { !hide.contains($0) }
        result[.hidden] = self[.hidden].filter { !show.contains($0) } + hide
        result[.alwaysHidden] = self[.alwaysHidden].filter { !show.contains($0) }
        return result
    }

    /// Whether a real arrangement agrees with this one, for every item present in both.
    func matches(_ current: SavedLayout) -> Bool {
        for section in MenuBarSection.allCases {
            let present = Set(current[section])
            let expected = self[section].filter { present.contains($0) }
            let actual = current[section].filter { self.section(of: $0) != nil }
            if expected != actual { return false }
        }
        return true
    }

    /// The single layout saved before there were profiles.
    static func loadLegacy() -> SavedLayout? {
        UserDefaults.standard.data(forKey: "savedLayout").flatMap { try? JSONDecoder().decode(SavedLayout.self, from: $0) }
    }
}

/// One item as shown in Menu Bar Layout.
struct LayoutEntry: Identifiable, Equatable {
    let item: MenuBarItem
    var image: NSImage?
    var id: ItemIdentity { item.identity }
    var isDraggable: Bool { item.isMovable && !(item.isBarkeeper && item.identity.name == ControlItems.Name.main.rawValue) }
    var isSpacer: Bool { item.isBarkeeper && item.identity.name.hasPrefix(SpacerItems.namePrefix) }
    var groupID: UUID? { item.isBarkeeper ? MenuBarGroup.id(fromName: item.identity.name) : nil }
    var width: CGFloat { max(item.frame.width, 16) }
}

/// State behind the Menu Bar Layout tab: reads the real bar, keeps the saved layout, applies changes.
@MainActor
final class LayoutModel: ObservableObject {
    enum Status: Equatable {
        case loading
        case organized
        case unorganized
        case organizing
        case failed(String)
        case noPermission
    }

    @Published private(set) var entries: [MenuBarSection: [LayoutEntry]] = [:]
    @Published private(set) var status: Status = .loading
    /// Changed through `beginDrag` and `endDrag`.
    @Published private(set) var dragging: ItemIdentity?
    @Published var dropTarget: (section: MenuBarSection, index: Int)?
    /// Group being edited in the sheet.
    @Published var editingGroup: MenuBarGroup?
    /// Every other app's item (any section, including group members), for the group editor palette.
    @Published private(set) var allItems: [LayoutEntry] = []

    private var snapshot: MenuBarSnapshot?
    /// The active profile's arrangement.
    private var saved: SavedLayout? {
        get { services.profiles.book.active.layout }
        set { services.profiles.setLayout(newValue, for: services.profiles.book.activeID) }
    }
    private var failedAttempt: [SavedLayout]?
    private let dragWatch: DragWatch
    /// Nil only when drawn in a snapshot test, where nothing reads the bar.
    private unowned let services: AppServices!

    /// `entries` and `status` are only passed by snapshot tests.
    init(services: AppServices?, entries: [MenuBarSection: [LayoutEntry]] = [:], status: Status = .loading,
         dragWatch: DragWatch = DragWatch()) {
        self.services = services
        self.dragWatch = dragWatch
        self.entries = entries
        self.status = status
    }

    func entries(in section: MenuBarSection) -> [LayoutEntry] { entries[section] ?? [] }

    // MARK: - Reading the bar

    private var pendingRefresh: Task<Void, Never>?

    /// Refresh for an outside change (apps, screens): coalesced, and deferred while Barkeeper is
    /// moving items or the user is dragging, so a mid-move scan never replaces the optimistic layout.
    func refreshWhenIdle() {
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            while let self, !Task.isCancelled,
                  self.status == .organizing || self.dragging != nil || self.services.mover.isMoving {
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard let self, !Task.isCancelled else { return }
            await self.refresh()
        }
    }

    /// `captureImages: false` keeps the images already shown (nobody is looking).
    func refresh(captureImages: Bool = true) async {
        guard Permission.accessibility.isGranted else {
            status = .noPermission
            return
        }
        if entries.isEmpty { status = .loading }
        // Right after launch Barkeeper's own items may not be on the bar yet; wait for the dividers.
        var found: MenuBarSnapshot?
        for _ in 0..<5 {
            found = await services.activeSnapshot()
            if found?.controlItem(.hidden) != nil && found?.controlItem(.alwaysHidden) != nil { break }
            try? await Task.sleep(for: .milliseconds(400))
        }
        guard let snap = found, snap.controlItem(.hidden) != nil else {
            status = .failed("Barkeeper's dividers were not found on the menu bar")
            return
        }
        snapshot = snap
        let images = captureImages && Permission.screenRecording.isGranted
            ? await ScreenCapture.images(windowIDs: snap.items.map(\.windowID)) : [:]

        let previous = Dictionary((allItems + entries.values.joined()).map { ($0.id, $0.image) }, uniquingKeysWith: { a, _ in a })
        var next: [MenuBarSection: [LayoutEntry]] = [:]
        var all: [LayoutEntry] = []
        let members = services.groups.allMembers
        for item in snap.items {
            if item.isBarkeeper, item.identity.name == ControlItems.Name.hidden.rawValue
                || item.identity.name == ControlItems.Name.alwaysHidden.rawValue { continue }
            guard let section = snap.section(of: item) else { continue }
            let image = images[item.windowID].map { NSImage(cgImage: $0, size: item.frame.size) } ?? previous[item.identity].flatMap { $0 } ?? item.appIcon
            let entry = LayoutEntry(item: item, image: image)
            if !item.isBarkeeper && item.isMovable { all.append(entry) }
            // Group members live inside their group, not in the section strips.
            if members.contains(item.identity) { continue }
            next[section, default: []].append(entry)
        }
        entries = next
        allItems = all
        if saved == nil {
            saved = currentLayout()
        }
        status = isOrganized() ? .organized : .unorganized
        if status == .organized { services.profiles.barArranged(for: services.profiles.book.activeID) }
    }

    private func currentLayout() -> SavedLayout {
        var layout = SavedLayout()
        for section in MenuBarSection.allCases {
            layout[section] = entries(in: section).filter(\.isDraggable).map(\.id)
        }
        return layout
    }

    /// The real bar matches the saved layout for every item present in both.
    private func isOrganized() -> Bool {
        saved?.matches(currentLayout()) ?? true
    }

    // MARK: - Editing

    func beginDrag(_ id: ItemIdentity) {
        dragging = id
        dragWatch.start { [weak self] in self?.endDrag() }
    }

    func endDrag() {
        dragWatch.stop()
        dragging = nil
        dropTarget = nil
    }

    /// Drop handler: moves `identity` to `index` within `section` (index counts draggable + fixed entries).
    func drop(_ identity: ItemIdentity, in section: MenuBarSection, at index: Int) async {
        guard let entry = MenuBarSection.allCases.lazy.compactMap({ s in self.entries(in: s).first { $0.id == identity } }).first,
              entry.isDraggable, let snapshot else { return }

        var list = entries(in: section).filter { $0.id != identity }
        let clamped = min(max(index, 0), list.count)
        // Never place anything right of an immovable system item (Control Center, clock).
        let lastMovable = (list.firstIndex { !$0.isDraggable && !$0.item.isBarkeeper }) ?? list.count
        let insertAt = section == .shown ? min(clamped, lastMovable) : clamped
        list.insert(entry, at: insertAt)

        let destination: Mover.Destination?
        if insertAt + 1 < list.count {
            destination = .leftOf(list[insertAt + 1].item.windowID)
        } else if insertAt > 0 {
            destination = .rightOf(list[insertAt - 1].item.windowID)
        } else {
            destination = snapshot.destination(for: section)
        }
        guard let destination else { return }

        // Optimistic update so the drop feels instant.
        for s in MenuBarSection.allCases { entries[s] = entries(in: s).filter { $0.id != identity } }
        entries[section] = list
        // The profile may have changed during the drag, with the bar still showing the previous one.
        let profile = services.profiles.arrangedID
        let before = services.profiles.book.profiles.first { $0.id == profile }?.layout
        let wanted = before.map { currentLayout().keepingAbsent(from: $0) } ?? currentLayout()

        status = .organizing
        let failures = await services.mover.perform([Mover.Move(item: entry.item, destination: destination)], on: snapshot.display)
        // Only a move that happened becomes the saved layout, of the profile it was made in.
        if failures.isEmpty { services.profiles.setLayout(wanted, for: profile) }
        await refresh()
        if let failure = failures.first {
            status = .failed(L("Could not move %@: %@", entry.item.displayName, L(failure.1.description)))
        }
    }

    // MARK: - Groups

    func addGroup() async {
        let group = services.groups.create()
        status = .organizing
        await services.placeNewItem(autosaveName: group.autosaveName)
        await refresh()
        editingGroup = group
    }

    func addSpacer() async {
        let name = services.spacers.add()
        status = .organizing
        await services.placeNewItem(autosaveName: SpacerItems.namePrefix + name)
        await refresh()
    }

    func editGroup(_ id: UUID) {
        editingGroup = services.groups.group(id: id)
    }

    /// Live preview while editing (icon/title/hover); membership is applied on `finishEditing`.
    func previewGroup(_ group: MenuBarGroup) {
        guard var stored = services.groups.group(id: group.id) else { return }
        stored.symbol = group.symbol
        stored.title = group.title
        stored.showOnHover = group.showOnHover
        services.groups.update(stored)
    }

    func finishEditing(_ group: MenuBarGroup) async {
        let old = services.groups.group(id: group.id)?.members ?? []
        services.groups.update(group)
        editingGroup = nil
        status = .organizing
        await services.applyGroupChange(old: old, new: group.members)
        await refresh()
    }

    func deleteGroup(_ group: MenuBarGroup) async {
        let old = services.groups.group(id: group.id)?.members ?? []
        services.groups.delete(group.id)
        editingGroup = nil
        status = .organizing
        await services.applyGroupChange(old: old, new: [])
        await refresh()
    }

    /// Applies the saved layout to the real bar.
    func organize() async {
        guard let saved, let snapshot else { return }
        let profile = services.profiles.book.activeID
        status = .organizing
        let byID = Dictionary(snapshot.items.map { ($0.identity, $0) }, uniquingKeysWith: { a, _ in a })
        // Group members live in Always Hidden whatever the layout remembers about them.
        let movable = Set(byID.values.filter(\.isMovable).map(\.identity)).subtracting(services.groups.allMembers)
        let moves = LayoutPlan.steps(from: currentLayout(), to: saved, movable: movable).compactMap { step -> Mover.Move? in
            let destination: Mover.Destination? = switch step.anchor {
            case .leftOf(let id): byID[id].map { .leftOf($0.windowID) }
            case .rightOf(let id): byID[id].map { .rightOf($0.windowID) }
            case .edge(let section): snapshot.destination(for: section)
            }
            guard let item = byID[step.id], let destination else { return nil }
            return Mover.Move(item: item, destination: destination)
        }
        let failures = await services.mover.perform(moves, on: snapshot.display)
        services.profiles.barArranged(for: profile)
        services.invalidateSnapshot()
        await refresh()
        if !failures.isEmpty {
            status = .failed(L("%lld item(s) could not be moved", failures.count))
        }
    }

    /// Welcome tour: shows exactly these items and hides the other apps' ones.
    func setVisible(_ visible: Set<ItemIdentity>) async {
        let items = Set(MenuBarSection.allCases.flatMap { entries(in: $0) }.filter { $0.isDraggable && !$0.item.isBarkeeper }.map(\.id))
        let current = currentLayout()
        let wanted = current.settingVisible(visible, among: items)
        guard wanted != current else { return }
        saved = saved.map { wanted.keepingAbsent(from: $0) } ?? wanted
        await organize()
    }

    /// Organizes only when the bar differs from the layout. An arrangement that could not be reached
    /// is not tried again until something changes, unless `retryFailed`.
    func organizeIfNeeded(retryFailed: Bool) async {
        await refresh(captureImages: false)
        guard status == .unorganized, let saved else { return }
        let attempt = [currentLayout(), saved]
        guard retryFailed || attempt != failedAttempt else { return }
        await organize()
        failedAttempt = status == .organized ? nil : [currentLayout(), saved]
    }
}
