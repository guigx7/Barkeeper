import AppKit
import Combine

/// Long-lived services shared across the app.
@MainActor
final class AppServices {
    static var shared: AppServices!

    let controlItems: ControlItems
    let hider: Hider
    let mover: Mover
    let spacers = SpacerItems()
    let barPanel = BarPanel()
    let groups = GroupStore()
    let profiles = ProfileStore()
    private(set) lazy var layout = LayoutModel(services: self)
    private(set) var organizer: AutoOrganizer?
    private var itemWatcher: ItemWatcher?
    let activator: ItemActivator
    let prefs = Preferences.shared
    let triggers = BarTriggers()
    let hotKeys = HotKeyCenter()
    let updater = Updater()
    let searchPanel = SearchPanel()
    let keepAwake = KeepAwake(power: PowerAssertion(), prefs: .shared)
    let lid = LidGuard(power: LidPower(), prefs: .shared)
    let monitor = Monitor()
    private var batteryWatcher: BatteryWatcher?
    private var subscriptions: Set<AnyCancellable> = []
    private var watcher: BarWatcher?
    /// Last full scan of the active bar; lets the Barkeeper Bar open without waiting for AX.
    private(set) var cachedSnapshot: MenuBarSnapshot?

    init() {
        controlItems = ControlItems()
        hider = Hider(items: controlItems)
        mover = Mover(hider: hider)
        activator = ItemActivator(mover: mover, hider: hider)
        hider.repairOrder = { [weak self] in await self?.repairControlItemOrder() }
        groups.onActivate = { [weak self] group, windowID, hover in
            Task { await self?.openGroup(group, anchorWindowID: windowID, hover: hover) }
        }
        // Hider changes from outside (auto rehide clicks) wait while an item's menu is open or items move.
        hider.isBusy = { [weak self] in
            guard let self else { return false }
            return self.activator.isBusy || self.mover.isMoving
        }
        triggers.isRevealed = { [weak self] in
            guard let self else { return false }
            return self.barPanel.isVisible || self.hider.state != .hidden
        }
        triggers.perform = { [weak self] action in self?.handleTrigger(action) }
        triggers.isOverRevealedUI = { [weak self] point in self?.barPanel.contains(cgPoint: point) ?? false }
        triggers.canHideNow = { [weak self] in
            guard let self else { return true }
            return !self.activator.isBusy && !self.mover.isMoving
        }
        triggers.start()
        prefs.$iconSymbol.combineLatest(prefs.$awakeTint, keepAwake.$session.map { $0 != nil }.removeDuplicates()).dropFirst()
            .sink { [weak self] symbol, tint, awake in self?.controlItems.setIcon(symbol, tint: awake ? tint.color : nil) }
            .store(in: &subscriptions)
        keepAwake.$session.map { $0 != nil }.removeDuplicates().dropFirst().sink { [lid] active in
            Task { await lid.sessionChanged(active: active) }
        }.store(in: &subscriptions)
        Task { [lid] in await lid.recover() }
        batteryWatcher = BatteryWatcher { [keepAwake] in keepAwake.batteryChanged($0) }
        hotKeys.perform = { [weak self] action in self?.handleShortcut(action) }
        prefs.$shortcuts.combineLatest(groups.$groups).sink { [weak self] shortcuts, groups in
            let actions = ShortcutAction.fixed + groups.map { .openGroup($0.id) }
            self?.hotKeys.set(Dictionary(uniqueKeysWithValues: actions.compactMap { a in shortcuts[a.id].map { (a, $0) } }))
        }.store(in: &subscriptions)
        watcher = BarWatcher(services: self)
        organizer = AutoOrganizer(services: self)
        itemWatcher = ItemWatcher(services: self)
        profiles.onSwitch = { [weak self] in self?.organizer?.request(urgent: true) }
        // Status item windows get their frames on the next layout pass.
        Task { [hider, weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            hider.apply(.hidden)
            try? await Task.sleep(for: .seconds(1))
            await self?.watcher?.placeNewItems()
            self?.profiles.displaysChanged()
            let imported = UserDefaults.standard.bool(forKey: Backup.organizeAfterLaunchKey)
            UserDefaults.standard.removeObject(forKey: Backup.organizeAfterLaunchKey)
            if imported || self?.prefs.autoOrganize == true { self?.organizer?.request(urgent: imported) }
        }
    }

    /// Moves the Barkeeper icon right of the Hidden divider and the Always Hidden divider left of it,
    /// touching only what is actually out of order (moving a divider changes which items it hides).
    func repairControlItemOrder() async {
        // Reached from a move session's restore: wait for it to end, or the repair's own move is refused.
        for _ in 0..<50 where mover.isMoving { try? await Task.sleep(for: .milliseconds(100)) }
        guard let mainID = controlItems.windowID(.main), let hiddenID = controlItems.windowID(.hidden),
              let ahID = controlItems.windowID(.alwaysHidden) else { return }
        let frames = Dictionary(WindowServer.windows(ids: [mainID, hiddenID, ahID]).map { ($0.windowID, $0.frame) },
                                uniquingKeysWith: { a, _ in a })
        guard let mainFrame = frames[mainID], let hiddenFrame = frames[hiddenID], let ahFrame = frames[ahID],
              let display = Displays.display(forMenuBarWindow: mainFrame, in: Displays.current()) else { return }
        let me = Bundle.main.bundleIdentifier ?? ""
        func item(_ id: CGWindowID, _ name: ControlItems.Name) -> MenuBarItem {
            MenuBarItem(identity: ItemIdentity(namespace: me, name: name.rawValue), windowID: id,
                        appPID: ProcessInfo.processInfo.processIdentifier,
                        windowOwnerPID: 0, displayID: display.id, frame: .zero, displayName: "Barkeeper", isOnScreen: true)
        }
        var moves: [Mover.Move] = []
        if mainFrame.midX < hiddenFrame.midX {
            moves.append(Mover.Move(item: item(mainID, .main), destination: .rightOf(hiddenID)))
        }
        if ahFrame.midX > hiddenFrame.midX {
            moves.append(Mover.Move(item: item(ahID, .alwaysHidden), destination: .leftOf(hiddenID)))
        }
        await mover.perform(moves, on: display)
    }

    func invalidateSnapshot() {
        cachedSnapshot = nil
    }

    /// The display showing the active menu bar: the one holding the Barkeeper icon's window, which
    /// carries its autosave name only there.
    func activeDisplay() -> DisplayInfo? {
        guard let mainID = controlItems.windowID(.main),
              let frame = WindowServer.windows(ids: [mainID]).first?.frame else { return nil }
        return Displays.display(forMenuBarWindow: frame, in: Displays.current())
    }

    /// Fresh snapshot of the active menu bar.
    func activeSnapshot() async -> MenuBarSnapshot? {
        let snapshots = await ItemScanner.scan()
        let snapshot = snapshots.first(where: \.isActive) ?? snapshots.first
        if snapshot != nil { cachedSnapshot = snapshot }
        return snapshot
    }

    /// Left edge of each of Barkeeper's own items, by name, from their own windows.
    var ownItemsMinX: [String: CGFloat] {
        let items = [controlItems.mainItem, controlItems.hiddenDivider, controlItems.alwaysHiddenDivider]
            + groups.allStatusItems + spacers.statusItems
        return Dictionary(items.compactMap { item in
            item.button?.window.map { (item.autosaveName ?? "", $0.frame.minX) }
        }, uniquingKeysWith: { a, _ in a })
    }

    /// Cached snapshot with frames re-read from the WindowServer (fast), or a full scan if the cache
    /// is missing or stale (a window vanished).
    func quickSnapshot() async -> MenuBarSnapshot? {
        // The active menu bar moves with the user between screens; each bar has its own item windows,
        // so a cache taken on another screen is stale even when all its windows still exist.
        if let cached = cachedSnapshot, let display = activeDisplay(), display.id != cached.display.id {
            Log.menuBar.info("Active menu bar moved to \(display.name, privacy: .public); rescanning")
            return await activeSnapshot()
        }
        if let cached = cachedSnapshot {
            let infos = Dictionary(WindowServer.windows(ids: cached.items.map(\.windowID)).map { ($0.windowID, $0) },
                                   uniquingKeysWith: { a, _ in a })
            if infos.count == cached.items.count {
                let items = cached.items.map { item -> MenuBarItem in
                    let frame = infos[item.windowID]?.frame ?? item.frame
                    return item.at(frame, isOnScreen: frame.maxX > cached.display.bounds.minX)
                }.sorted { $0.frame.minX < $1.frame.minX }
                Task { _ = await self.activeSnapshot() } // refresh the cache in the background
                return MenuBarSnapshot(display: cached.display, isActive: true, items: items)
            }
        }
        return await activeSnapshot()
    }

    // MARK: - Triggers

    /// Click / scroll / hover on empty menu bar space.
    private func handleTrigger(_ action: BarTriggers.Action) {
        // While items move or an item's menu is open the dividers belong to that operation.
        if mover.isMoving || activator.isBusy, !isSystemAction(action) { return }
        let revealed = barPanel.isVisible || hider.state != .hidden
        switch action {
        case .reveal:
            if !revealed { handleIconClick([]) }
        case .hide:
            if barPanel.isVisible { barPanel.close(animated: true) }
            if hider.state != .hidden { hider.apply(.hidden) }
        case .run(let barAction):
            switch barAction {
            case .none: break
            case .toggleHidden: handleTrigger(revealed ? .hide : .reveal)
            case .showHidden: handleTrigger(.reveal)
            case .hideHidden: handleTrigger(.hide)
            case .desktopLeft: SpaceSwitcher.move(.left)
            case .desktopRight: SpaceSwitcher.move(.right)
            case .missionControl: MissionControl.show(.all)
            case .appExpose: MissionControl.show(.frontApp)
            case .showDesktop: MissionControl.show(.desktop)
            }
        }
    }

    /// Actions that don't touch the menu bar can run any time.
    private func isSystemAction(_ action: BarTriggers.Action) -> Bool {
        guard case .run(let a) = action else { return false }
        return [.desktopLeft, .desktopRight, .missionControl, .appExpose, .showDesktop].contains(a)
    }

    /// Accessibility was granted or removed while running: start what could not start at launch. An event
    /// tap doesn't survive losing the permission, so it is always made again.
    func accessibilityChanged(_ granted: Bool) {
        triggers.stop()
        guard granted else { return }
        triggers.start()
        invalidateSnapshot()
        watcher?.scheduleNewItemCheck()
        if layout.status == .noPermission { layout.refreshWhenIdle() }
    }

    // MARK: - Lid

    /// Explains the permission before macOS asks for the password.
    func setLidClosed(_ on: Bool) {
        if on, !lid.isAuthorized {
            let alert = NSAlert()
            alert.messageText = L("Keep working with the lid closed?")
            alert.informativeText = L("macOS asks for an administrator password once. Barkeeper then adds a rule that lets your account turn sleep off and on without a password. Other apps in your account could use it too. It stays until you remove it in Settings → Keep Awake.")
            alert.addButton(withTitle: L("Continue"))
            alert.addButton(withTitle: L("Cancel"))
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let installing = on && !lid.isAuthorized
        Task {
            await lid.setEnabled(on)
            // The panel closed for the password, so it can't show what went wrong.
            guard installing, let message = lid.message else { return }
            let alert = NSAlert()
            alert.messageText = message
            NSApp.activate()
            alert.runModal()
        }
    }

    // MARK: - Shortcuts and search

    /// Asks for permissions; set by the app delegate.
    var requestPermissions: (() -> Void)?

    private func handleShortcut(_ action: ShortcutAction) {
        guard Permission.accessibility.isGranted else {
            requestPermissions?()
            return
        }
        switch action {
        case .search: toggleSearch()
        case .toggleHidden: handleIconClick([], keyboard: true)
        case .showAlwaysHidden: show(.alwaysHidden, at: .automatic, keyboard: true)
        case .openGroup(let id):
            guard !mover.isMoving, !activator.isBusy, let group = groups.group(id: id) else { return }
            Task { await openGroup(group, anchorWindowID: groups.windowID(of: group), hover: false, keyboard: true) }
        }
    }

    func toggleSearch() {
        if searchPanel.isVisible {
            searchPanel.close()
            return
        }
        guard !mover.isMoving, !activator.isBusy else { return }
        if barPanel.isVisible { barPanel.close(animated: false) }
        searchPanel.show(itemAppearance: menuBarAppearance)
        Task { await loadSearch() }
    }

    private func loadSearch() async {
        guard let snapshot = await quickSnapshot() else {
            searchPanel.load([])
            return
        }
        let items = snapshot.items.filter { !$0.isBarkeeper }
        let images = await itemImages(items)
        // Hidden items first: they are the ones worth searching for.
        let order: [MenuBarSection] = [.hidden, .alwaysHidden, .shown]
        let entries = items.map { item in
            SearchPanel.Entry(item: item, image: images[item.windowID],
                              appName: item.appPID.flatMap { NSRunningApplication(processIdentifier: $0) }.map(ItemNaming.appName),
                              section: snapshot.section(of: item))
        }
        searchPanel.onSelect = { [weak self] item, button in
            Task { await self?.activator.activate(item, button: button, in: snapshot) }
        }
        searchPanel.load(order.flatMap { section in entries.filter { $0.section == section } } + entries.filter { $0.section == nil })
    }

    /// How the menu bar draws its items. It depends on the wallpaper, not on the system theme.
    var menuBarAppearance: NSAppearance? { controlItems.mainItem.button?.effectiveAppearance }

    /// Images of items, or their app's icon when they can't be captured.
    private func itemImages(_ items: [MenuBarItem]) async -> [CGWindowID: NSImage] {
        let captured = Permission.screenRecording.isGranted ? await ScreenCapture.images(windowIDs: items.map(\.windowID)) : [:]
        var result: [CGWindowID: NSImage] = [:]
        for item in items {
            result[item.windowID] = captured[item.windowID].map { NSImage(cgImage: $0, size: item.frame.size) } ?? item.appIcon
        }
        return result
    }

    // MARK: - Barkeeper icon

    /// Click on the Barkeeper icon: runs what the user chose for the keys held.
    func handleIconClick(_ flags: NSEvent.ModifierFlags, keyboard: Bool = false) {
        let click = IconClick.Modifier(flags).map { prefs.iconClicks[$0] ?? $0.standard } ?? .plain
        switch click.action {
        case .nothing: break
        case .search: toggleSearch()
        case .settings: openSettings?()
        case .hidden: show(.hidden, at: click.place, keyboard: keyboard)
        case .alwaysHidden: show(.alwaysHidden, at: click.place, keyboard: keyboard)
        case .all: show(.all, at: click.place, keyboard: keyboard)
        }
    }

    /// Opens the settings window; set by the app delegate.
    var openSettings: (() -> Void)?

    enum HiddenItems {
        case hidden, alwaysHidden, all

        var sections: [MenuBarSection] {
            switch self {
            case .hidden: [.hidden]
            case .alwaysHidden: [.alwaysHidden]
            case .all: [.hidden, .alwaysHidden]
            }
        }
        /// On the real bar, Always Hidden can't be shown without Hidden.
        var revealed: Hider.State { self == .hidden ? .revealedHidden : .revealedAll }
    }

    /// Shows hidden items, or hides them again if any are showing.
    private func show(_ items: HiddenItems, at place: IconClick.Place, keyboard: Bool = false) {
        // Items are being moved: the dividers belong to that session until it ends. A click can't
        // land while an item's menu is open, but a shortcut can.
        guard !mover.isMoving, !(keyboard && activator.isBusy) else { return }
        if barPanel.isVisible {
            barPanel.close(animated: true)
        } else if hider.state != .hidden {
            hider.apply(.hidden)
        } else if place == .menuBar || (place == .automatic && !prefs.useBarkeeperBar) {
            hider.apply(items.revealed)
        } else {
            Task { await openBar(items, place: place, keyboard: keyboard) }
        }
    }

    private func openBar(_ hidden: HiddenItems, place: IconClick.Place, keyboard: Bool) async {
        guard let snapshot = await quickSnapshot(), let main = snapshot.controlItem(.main) else {
            // macOS 27 doesn't tell where the items are; a click must still show them.
            Log.menuBar.notice("Barkeeper's icon was not found on the menu bar; using the bar itself")
            hider.toggle(hidden.revealed)
            return
        }
        if place == .automatic, prefs.barOnlyOnNotch, !snapshot.display.hasNotch {
            hider.toggle(hidden.revealed)
            return
        }
        let sections = hidden.sections
        let members = groups.allMembers
        let items = snapshot.items.filter { item in
            !item.isBarkeeper && !members.contains(item.identity)
                && snapshot.section(of: item).map(sections.contains) == true
        }
        guard !items.isEmpty else {
            Log.menuBar.info("Barkeeper Bar: nothing to show")
            return
        }
        await presentBar(items, snapshot: snapshot, anchor: main.frame, anchorWindowID: main.windowID, keyboard: keyboard)
    }

    // MARK: - Groups

    private func openGroup(_ group: MenuBarGroup, anchorWindowID: CGWindowID?, hover: Bool, keyboard: Bool = false) async {
        if barPanel.isVisible {
            let sameGroup = barPanel.anchorWindowID == anchorWindowID
            // Hover only opens: hovering the icon of the group already shown leaves it open.
            if sameGroup && hover { return }
            barPanel.close(animated: !sameGroup)
            if sameGroup { return }
        }
        guard let snapshot = await quickSnapshot() else { return }
        let byID = Dictionary(snapshot.items.map { ($0.identity, $0) }, uniquingKeysWith: { a, _ in a })
        let items = group.members.compactMap { byID[$0] }
        let anchor = anchorWindowID.flatMap { id in WindowServer.windows(ids: [id]).first?.frame }
            ?? snapshot.controlItem(.main)?.frame ?? .zero
        guard !items.isEmpty else {
            Log.menuBar.info("Group \(group.id, privacy: .public) has no running members")
            return
        }
        await presentBar(items, snapshot: snapshot, anchor: anchor, anchorWindowID: anchorWindowID, keyboard: keyboard)
    }

    /// Applies membership changes on the real bar: new members go to Always Hidden, removed members
    /// go back to Hidden.
    func applyGroupChange(old: [ItemIdentity], new: [ItemIdentity]) async {
        let added = Set(new).subtracting(old), removed = Set(old).subtracting(new)
        guard !added.isEmpty || !removed.isEmpty, let snapshot = await activeSnapshot(),
              let hidden = snapshot.controlItem(.hidden), let ah = snapshot.controlItem(.alwaysHidden) else { return }
        var moves: [Mover.Move] = []
        for item in snapshot.items where item.isMovable {
            if added.contains(item.identity), snapshot.section(of: item) != .alwaysHidden {
                moves.append(Mover.Move(item: item, destination: .leftOf(ah.windowID)))
            } else if removed.contains(item.identity) {
                moves.append(Mover.Move(item: item, destination: .leftOf(hidden.windowID)))
            }
        }
        await mover.perform(moves, on: snapshot.display)
    }

    /// New status items appear at the far left (inside Always Hidden). Move one next to the
    /// Barkeeper icon, at the left end of the shown items.
    func placeNewItem(autosaveName: String) async {
        var windowID: CGWindowID?
        for _ in 0..<10 {
            windowID = WindowServer.allWindows().first {
                $0.layer == WindowServer.statusItemLayer && $0.title == autosaveName
            }?.windowID
            if windowID != nil { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let windowID, let mainID = controlItems.windowID(.main),
              let mainFrame = WindowServer.windows(ids: [mainID]).first?.frame,
              let display = Displays.display(forMenuBarWindow: mainFrame, in: Displays.current()) else { return }
        let item = MenuBarItem(identity: ItemIdentity(namespace: Bundle.main.bundleIdentifier ?? "", name: autosaveName),
                               windowID: windowID, appPID: ProcessInfo.processInfo.processIdentifier, windowOwnerPID: 0,
                               displayID: display.id, frame: .zero, displayName: autosaveName, isOnScreen: false)
        await mover.perform([Mover.Move(item: item, destination: .rightOf(mainID))], on: display)
    }

    // MARK: - Panel

    private func presentBar(_ items: [MenuBarItem], snapshot: MenuBarSnapshot, anchor: CGRect, anchorWindowID: CGWindowID?,
                            keyboard: Bool) async {
        let images = await itemImages(items)
        let entries = items.map { item in
            BarPanel.Entry(item: item, image: images[item.windowID])
        }
        barPanel.onSelect = { [weak self] item, button in
            guard let self else { return }
            self.barPanel.close(animated: true)
            Task { await self.activator.activate(item, button: button, in: snapshot) }
        }
        barPanel.show(entries, anchor: anchor, anchorWindowID: anchorWindowID, display: snapshot.display,
                      appearance: menuBarAppearance, keyboard: keyboard)
    }

    /// Shows items under the Barkeeper icon and hides them after a while, unless the pointer is on them.
    func showBriefly(_ items: [MenuBarItem], in snapshot: MenuBarSnapshot, for duration: Duration) async {
        guard let main = snapshot.controlItem(.main) else { return }
        await presentBar(items, snapshot: snapshot, anchor: main.frame, anchorWindowID: main.windowID, keyboard: false)
        let shown = barPanel.presentation
        Task {
            repeat { try? await Task.sleep(for: duration) } while barPanel.contains(cgPoint: EventSynth.cursorLocation)
            if barPanel.presentation == shown, barPanel.isVisible { barPanel.close(animated: true) }
        }
    }

    func move(_ item: MenuBarItem, to section: MenuBarSection) async {
        guard let snapshot = await activeSnapshot(),
              let current = snapshot.items.first(where: { $0.identity == item.identity }),
              let destination = snapshot.destination(for: section) else {
            Log.menuBar.error("Cannot move \(item.identity.description, privacy: .public): missing snapshot or control items")
            return
        }
        await mover.perform([Mover.Move(item: current, destination: destination)], on: snapshot.display)
    }
}
