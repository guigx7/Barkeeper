import AppKit

/// Opens the real menu of a hidden item: moves it temporarily into the visible part of the bar,
/// clicks it, waits for its menu to close and moves it back where it was.
@MainActor
final class ItemActivator {
    private let mover: Mover
    private let hider: Hider
    private let prefs: Preferences
    private(set) var isBusy = false
    private let cover = BarCover()

    init(mover: Mover, hider: Hider, prefs: Preferences = .shared) {
        self.mover = mover
        self.hider = hider
        self.prefs = prefs
    }

    /// Opens the item's real menu without touching the pointer when possible: reveal its section
    /// (dividers shrink), press it through Accessibility, rehide once the menu closes. An item that
    /// can't be pressed gets one click where it is. Moving the item with ⌘-drag is only for items that
    /// don't fit on screen even when revealed.
    ///
    /// A right click has no Accessibility equivalent, so it is always a synthetic click.
    func activate(_ item: MenuBarItem, button: MouseButton = .left, in snapshot: MenuBarSnapshot) async {
        guard !isBusy, !mover.isMoving else { return }
        isBusy = true
        defer { isBusy = false }

        if AgentBar.isUsed {
            await activateThroughAgent(item, button: button, in: snapshot)
            return
        }

        if snapshot.section(of: item) == .shown, let frame = await waitUntilVisible(item, on: snapshot.display) {
            // Already on the bar: nothing to reveal or cover.
            let before = Set(WindowServer.onScreenWindows().map(\.windowID))
            let owner = await open(item, button: button, frame: frame, in: snapshot)
            await waitForMenuToClose(of: item, owner: owner, ignoring: before)
            return
        }

        let started = ContinuousClock.now
        let previous = hider.state
        let section = snapshot.section(of: item)
        // Freeze the bars so only the clicked item shows up when its section is revealed underneath.
        let displays = Displays.current()
        cover.show(on: displays)
        defer { cover.close() }
        hider.apply(section == .alwaysHidden ? .revealedAll : .revealedHidden)

        if let frame = await waitUntilVisible(item, on: snapshot.display) {
            uncover(item, displays: displays, active: snapshot.display)
            let before = Set(WindowServer.onScreenWindows().map(\.windowID))
            let owner = await open(item, button: button, frame: frame, in: snapshot)
            Log.menuBar.info("Opened \(item.identity.description, privacy: .public) in place in \(started.duration(to: .now), privacy: .public)")
            await waitForMenuToClose(of: item, owner: owner, ignoring: before)
            hider.apply(previous)
            // Let the dividers collapse before lifting the still image.
            try? await Task.sleep(for: .milliseconds(120))
            return
        }
        Log.menuBar.notice("\(item.identity.description, privacy: .public) does not fit on screen; moving it")
        hider.apply(previous)
        cover.close()
        try? await Task.sleep(for: .milliseconds(100))
        await activateByMoving(item, button: button, in: snapshot)
    }

    /// macOS 27: the system opens hidden items where they are. A right click needs a place to click, so
    /// the item is shown for as long as its menu is open.
    private func activateThroughAgent(_ item: MenuBarItem, button: MouseButton, in snapshot: MenuBarSnapshot) async {
        guard let pid = item.appPID, let main = snapshot.controlItem(.main) else { return }
        let before = Set(WindowServer.onScreenWindows().map(\.windowID))
        if button == .left {
            guard await AgentBar.press(item, iconMinX: main.frame.minX) else {
                Log.menuBar.error("Could not open \(item.identity.description, privacy: .public)")
                return
            }
            await waitForMenuToClose(of: item, owner: pid, ignoring: before)
            return
        }
        let previous = hider.state
        if let section = snapshot.section(of: item), section != .shown {
            hider.apply(section == .alwaysHidden ? .revealedAll : .revealedHidden)
            try? await Task.sleep(for: .milliseconds(400))
        }
        // The owner lists the item only while it is really on screen.
        let frame = await Task.detached { AX.extrasMenuBarItems(pid: pid).compactMap(AX.frame).first { abs($0.width - item.frame.width) <= 6 } }.value
        if let frame {
            click(at: CGPoint(x: frame.midX, y: frame.midY), button: .right)
            await waitForMenuToClose(of: item, owner: pid, ignoring: before)
        } else {
            Log.menuBar.notice("\(item.identity.description, privacy: .public) does not fit on screen; no right click")
        }
        if hider.state != previous { hider.apply(previous) }
    }

    /// Opens an item that is on screen: pressed through Accessibility, or clicked if that fails.
    /// Returns the app that owns it.
    private func open(_ item: MenuBarItem, button: MouseButton, frame: CGRect, in snapshot: MenuBarSnapshot) async -> pid_t {
        let pid = item.appPID ?? item.windowOwnerPID
        if button == .right {
            click(at: CGPoint(x: frame.midX, y: frame.midY), button: .right)
            return pid
        }
        let (index, count) = position(of: item, in: snapshot)
        let others = NSWorkspace.shared.runningApplications.map(\.processIdentifier)
        if let owner = await AX.pressMenuBarItem(pid: pid, frame: frame, index: index, count: count, others: others) { return owner }
        Log.menuBar.notice("AXPress failed for \(item.identity.description, privacy: .public); clicking it")
        click(at: CGPoint(x: frame.midX, y: frame.midY), button: .left)
        return pid
    }

    /// Opens the cover over the clicked item and over Barkeeper's own shown items (the capture
    /// cannot see this app's own status items, and they do not move when a section is revealed), on
    /// every display: each display mirrors the bar in the same order.
    private func uncover(_ item: MenuBarItem, displays: [DisplayInfo], active: DisplayInfo) {
        var byDisplay = Displays.assignMenuBarWindows(ItemScanner.itemWindows(), in: displays)
        for id in byDisplay.keys { byDisplay[id]?.sort { $0.frame.minX < $1.frame.minX } }
        guard let activeWindows = byDisplay[active.id],
              let itemIndex = activeWindows.firstIndex(where: { $0.windowID == item.windowID }) else { return }
        let dividers = Set([ControlItems.Name.hidden.rawValue, ControlItems.Name.alwaysHidden.rawValue])
        let ownTitles = Set(ControlItems.Name.allCases.map(\.rawValue))
        let ownIndices = activeWindows.indices.filter { i in
            let title = activeWindows[i].title ?? ""
            let own = ownTitles.contains(title) || title.hasPrefix(MenuBarGroup.namePrefix) || title.hasPrefix(SpacerItems.namePrefix)
            return own && !dividers.contains(title)
        }
        let indices = [itemIndex] + ownIndices
        for display in displays {
            guard let windows = byDisplay[display.id], windows.count == activeWindows.count else { continue }
            cover.punchHoles(indices.map { windows[$0].frame }, on: display)
        }
    }

    /// Index of the item among the items of the same app (left → right) and how many there are.
    private func position(of item: MenuBarItem, in snapshot: MenuBarSnapshot) -> (Int, Int) {
        let siblings = snapshot.items.filter { $0.identity.namespace == item.identity.namespace && $0.appPID == item.appPID }
        return (siblings.firstIndex { $0.windowID == item.windowID } ?? 0, siblings.count)
    }

    /// Frame of the item once revealed, or nil if it stays off screen / behind the notch.
    private func waitUntilVisible(_ item: MenuBarItem, on display: DisplayInfo) async -> CGRect? {
        let deadline = ContinuousClock.now + .milliseconds(500)
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(30))
            guard let frame = WindowServer.windows(ids: [item.windowID]).first?.frame else { return nil }
            let onScreen = frame.minX >= display.bounds.minX && frame.maxX <= display.bounds.maxX
            let behindNotch = display.notchSpan.map { frame.maxX > $0.lowerBound && frame.minX < $0.upperBound } ?? false
            if onScreen && !behindNotch { return frame }
        }
        return nil
    }

    /// Fallback: ⌘-drag the item into view, click it, wait, move it back. Moves the pointer.
    private func activateByMoving(_ item: MenuBarItem, button: MouseButton, in snapshot: MenuBarSnapshot) async {
        guard let main = snapshot.controlItem(.main) else { return }
        let display = snapshot.display

        // Where to put it back: left of its right neighbour, else right of its left neighbour.
        let order = snapshot.items
        guard let index = order.firstIndex(where: { $0.windowID == item.windowID }) else { return }
        let back: Mover.Destination = index + 1 < order.count
            ? .leftOf(order[index + 1].windowID) : .rightOf(order[index - 1].windowID)

        // Where to show it: left of the Barkeeper icon, or right of the shown items if that spot is
        // behind the notch / off screen.
        var destination = Mover.Destination.leftOf(main.windowID)
        let wouldStart = main.frame.minX - item.frame.width
        let blocked = wouldStart < display.bounds.minX
            || (display.notchSpan.map { wouldStart < $0.upperBound && main.frame.minX > $0.lowerBound } ?? false)
        if blocked, prefs.showItemsToRight,
           let fixed = order.first(where: { !$0.isMovable && $0.frame.minX > main.frame.maxX }) {
            destination = .leftOf(fixed.windowID)
        }

        let started = ContinuousClock.now
        let failures = await mover.perform([Mover.Move(item: item, destination: destination)], on: display)
        guard failures.isEmpty, let frame = WindowServer.windows(ids: [item.windowID]).first?.frame else {
            Log.menuBar.error("Activate \(item.identity.description, privacy: .public): could not bring item into view")
            return
        }

        let before = Set(WindowServer.onScreenWindows().map(\.windowID))
        let owner = await open(item, button: button, frame: frame, in: snapshot)
        Log.menuBar.info("Activated \(item.identity.description, privacy: .public) in \(started.duration(to: .now), privacy: .public)")

        await waitForMenuToClose(of: item, owner: owner, ignoring: before)

        let refreshed = await mover.perform([Mover.Move(item: item, destination: back)], on: display)
        if !refreshed.isEmpty {
            Log.menuBar.error("Activate \(item.identity.description, privacy: .public): could not move item back")
        }
    }

    private func click(at point: CGPoint, button: MouseButton) {
        let (down, up, cgButton): (CGEventType, CGEventType, CGMouseButton) = button == .left
            ? (.leftMouseDown, .leftMouseUp, .left) : (.rightMouseDown, .rightMouseUp, .right)
        let saved = EventSynth.cursorLocation
        EventSynth.post(.mouseMoved, at: point, command: false)
        EventSynth.post(down, at: point, command: false, button: cgButton)
        EventSynth.post(up, at: point, command: false, button: cgButton)
        EventSynth.warpCursor(to: saved)
    }

    /// Waits for the menu/popover the click opened (a new non-normal window of the item's app or of
    /// the menu bar host) to appear and then disappear. Items without a menu return after a short wait.
    private func waitForMenuToClose(of item: MenuBarItem, owner: pid_t, ignoring before: Set<CGWindowID>) async {
        let owners = Set([owner, item.windowOwnerPID])
        func menuWindows() -> Set<CGWindowID> {
            // Menus live above normal windows; popovers may sit at status level but are taller than the bar.
            Set(WindowServer.onScreenWindows().filter { w in
                guard !before.contains(w.windowID), owners.contains(w.ownerPID), w.windowID != item.windowID else { return false }
                return w.layer == WindowServer.statusItemLayer ? w.frame.height > 40 : w.layer != 0
            }.map(\.windowID))
        }

        var opened: Set<CGWindowID> = []
        let appearDeadline = ContinuousClock.now + .milliseconds(1500)
        while ContinuousClock.now < appearDeadline {
            try? await Task.sleep(for: .milliseconds(80))
            opened = menuWindows()
            if !opened.isEmpty { break }
        }
        guard !opened.isEmpty else {
            Log.menuBar.info("No menu window detected for \(item.identity.description, privacy: .public)")
            return
        }
        // Menus can stay open for a long time; poll gently, give up after 10 minutes.
        let closeDeadline = ContinuousClock.now + .seconds(600)
        while ContinuousClock.now < closeDeadline {
            try? await Task.sleep(for: .milliseconds(150))
            let onScreen = Set(WindowServer.onScreenWindows().map(\.windowID))
            if opened.isDisjoint(with: onScreen) { return }
        }
    }
}
