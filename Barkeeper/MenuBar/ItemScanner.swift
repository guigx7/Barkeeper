import AppKit
import os

/// Enumerates menu bar items per display.
///
/// - macOS 14–15: item windows belong to the owning app's process.
/// - macOS 26+: every item window belongs to Control Center and the window title carries the
///   app's bundle ID or the item's autosave name, depending on the display. The owning app is
///   recovered by matching the window frame against the apps' `AXExtrasMenuBar` items, which
///   macOS reports only for the active menu bar.
enum ItemScanner {
    struct AppRef: Sendable {
        let pid: pid_t
        let bundleID: String?
        let name: String
    }

    private struct AXItem {
        let app: AppRef
        let identifier: String?
        let label: String?
        let frame: CGRect
    }

    @MainActor
    static func scan() async -> [MenuBarSnapshot] {
        let displays = Displays.current()
        if AgentBar.isUsed, let services = AppServices.shared {
            let own = services.ownItemsMinX
            let alwaysHidden = Set(services.profiles.book.active.layout?[.alwaysHidden] ?? [])
            return await Task.detached(priority: .userInitiated) {
                AgentBar.scan(ownMinX: own, alwaysHidden: alwaysHidden, displays: displays).map { [$0] } ?? []
            }.value
        }
        let apps = NSWorkspace.shared.runningApplications.map {
            AppRef(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier, name: $0.localizedName ?? "?")
        }
        return await Task.detached(priority: .userInitiated) {
            scanSync(displays: displays, apps: apps)
        }.value
    }

    /// Window frames and AX frames are read at slightly different moments; if the bar moved in between
    /// (e.g. a divider resized), some windows find no AX partner. Retry a couple of times.
    nonisolated static func scanSync(displays: [DisplayInfo], apps: [AppRef]) -> [MenuBarSnapshot] {
        var result: [MenuBarSnapshot] = []
        for attempt in 0..<3 {
            var unmatched = 0
            result = scanOnce(displays: displays, apps: apps, unmatched: &unmatched)
            if unmatched == 0 { break }
            Log.menuBar.notice("Scan attempt \(attempt): \(unmatched) items without AX match, retrying")
            Thread.sleep(forTimeInterval: 0.15)
        }
        return result
    }

    private nonisolated static func scanOnce(displays: [DisplayInfo], apps: [AppRef], unmatched: inout Int) -> [MenuBarSnapshot] {
        let started = Date()
        let appsByPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let windows = itemWindows()
        let axItems = apps.flatMap(axItems(of:))

        // Active bar = the display where AX reports item frames.
        let activeID = axItems.lazy.compactMap { Displays.display(forMenuBarWindow: $0.frame.insetBy(dx: 0, dy: -4), in: displays) }.first?.id
            ?? axItems.compactMap { ax in displays.first { $0.bounds.minY <= ax.frame.midY && ax.frame.midY <= $0.bounds.minY + 40 } }.first?.id

        let byDisplay = Displays.assignMenuBarWindows(windows, in: displays)

        // Resolve identities on the active display first (AX available there).
        var snapshots: [MenuBarSnapshot] = []
        var activeItems: [MenuBarItem] = []
        if let activeID, let display = displays.first(where: { $0.id == activeID }) {
            let sorted = (byDisplay[activeID] ?? []).sorted { $0.frame.minX < $1.frame.minX }
            activeItems = resolve(sorted, display: display, axItems: axItems, appsByPID: appsByPID, unmatched: &unmatched)
            snapshots.append(MenuBarSnapshot(display: display, isActive: true, items: activeItems))
        }

        // Other displays show mostly the same items; borrow their identities.
        for display in displays where display.id != activeID {
            let sorted = (byDisplay[display.id] ?? []).sorted { $0.frame.minX < $1.frame.minX }
            let items = mirror(sorted, display: display, reference: activeItems, appsByPID: appsByPID)
            snapshots.append(MenuBarSnapshot(display: display, isActive: false, items: items))
        }

        let ms = Int(Date().timeIntervalSince(started) * 1000)
        Log.menuBar.info("Scan: \(windows.count) windows, \(axItems.count) AX items, \(snapshots.count) displays in \(ms) ms")
        return snapshots
    }

    // MARK: - Sources

    /// Status-layer windows that are menu bar items (excludes macOS drag clones and empty windows).
    nonisolated static func itemWindows() -> [WindowInfo] {
        let all = WindowServer.allWindows()
        var candidates = all.filter {
            $0.layer == WindowServer.statusItemLayer && $0.frame.width > 0 && $0.frame.height > 0
                && $0.ownerName != "Window Server"
        }
        // Prefer the WindowServer's own menu bar list to drop popovers/panels living at status level.
        // The list omits the calling process's own items, so keep Barkeeper's windows explicitly.
        if let ids = WindowServer.menuBarWindowIDs() {
            let set = Set(ids)
            let ownTitles = Set(ControlItems.Name.allCases.map(\.rawValue) + [Bundle.main.bundleIdentifier ?? ""])
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let filtered = candidates.filter {
                set.contains($0.windowID) || $0.ownerPID == ownPID || ownTitles.contains($0.title ?? "")
                    || ($0.title ?? "").hasPrefix("BarkeeperSpacer-") || ($0.title ?? "").hasPrefix("BarkeeperGroup-")
            }
            if !filtered.isEmpty { candidates = filtered }
        }
        return candidates
    }

    private nonisolated static func axItems(of app: AppRef) -> [AXItem] {
        AX.extrasMenuBarItems(pid: app.pid).compactMap { el in
            guard let frame = AX.frame(el), frame.width > 0 else { return nil }
            let label = [AX.attribute(el, kAXDescriptionAttribute, as: String.self),
                         AX.attribute(el, kAXTitleAttribute, as: String.self)]
                .compactMap { $0 }.first { !$0.isEmpty }
            return AXItem(app: app, identifier: AX.attribute(el, "AXIdentifier", as: String.self),
                          label: label, frame: frame)
        }
    }

    // MARK: - Resolution

    /// Owners found by past scans, by window. An item keeps its window while it exists, so an app that
    /// is late to report where its item moved to is still recognized.
    private struct Owner {
        let app: AppRef
        let identifier: String?
        let label: String?
    }

    private static let owners = OSAllocatedUnfairLock(initialState: [CGWindowID: Owner]())

    private nonisolated static func remember(_ found: [CGWindowID: Owner], existing: Set<CGWindowID>) {
        owners.withLock { known in
            known = known.filter { existing.contains($0.key) }.merging(found) { _, new in new }
        }
    }

    private nonisolated static func resolve(_ windows: [WindowInfo], display: DisplayInfo, axItems: [AXItem],
                                            appsByPID: [pid_t: AppRef], unmatched: inout Int) -> [MenuBarItem] {
        let known = owners.withLock { $0 }
        var found: [CGWindowID: Owner] = [:]
        var missing = 0
        let resolved: [(WindowInfo, Owner?)] = windows.map { w in
            let ax = axItems.filter { matches($0, w) }
                .min { abs($0.frame.midX - w.frame.midX) < abs($1.frame.midX - w.frame.midX) }
            if let ax {
                let owner = Owner(app: ax.app, identifier: ax.identifier, label: ax.label)
                found[w.windowID] = owner
                return (w, owner)
            }
            if let owner = known[w.windowID], appsByPID[owner.app.pid] != nil { return (w, owner) }
            missing += 1
            // On the bars of other displays the title is the owning app's bundle ID.
            let app = w.title.flatMap(looksLikeBundleID).flatMap { id in appsByPID.values.first { $0.bundleID == id } }
            return (w, app.map { Owner(app: $0, identifier: nil, label: nil) })
        }
        unmatched = missing
        // While the bar is moving a frame can match its neighbour's; only a complete match is kept.
        if missing == 0, found.count == windows.count { remember(found, existing: Set(allItemIDs())) }

        let siblings = Dictionary(grouping: resolved.compactMap { $0.1?.app.pid }, by: { $0 }).mapValues(\.count)
        var indexPerApp: [String: Int] = [:]
        return resolved.map { w, owner in
            let windowOwner = appsByPID[w.ownerPID]
            let app = owner?.app ?? windowOwner
            let title = w.title?.isEmpty == false ? w.title : nil
            let namespace = owner?.app.bundleID ?? title.flatMap(looksLikeBundleID) ?? app?.bundleID ?? w.ownerName
            let index = indexPerApp[namespace, default: 0]
            indexPerApp[namespace] = index + 1
            let name = owner?.identifier
                ?? title.flatMap { looksLikeBundleID($0) == nil ? $0 : nil }
                ?? "#\(index)"
            let appName = app.map { NSRunningApplication(processIdentifier: $0.pid).map(ItemNaming.appName) ?? $0.name }
            let shown = ItemNaming.name(label: owner?.label, appName: appName ?? namespace,
                                        isControlCenter: namespace == "com.apple.controlcenter",
                                        siblings: owner.flatMap { siblings[$0.app.pid] } ?? 1)
            return MenuBarItem(identity: ItemIdentity(namespace: namespace, name: name), windowID: w.windowID,
                               appPID: owner?.app.pid ?? (windowOwner?.bundleID == "com.apple.controlcenter" ? nil : w.ownerPID),
                               windowOwnerPID: w.ownerPID, displayID: display.id, frame: w.frame,
                               displayName: shown.title, isOnScreen: w.frame.maxX > display.bounds.minX, aliases: shown.aliases)
        }
    }

    private nonisolated static func allItemIDs() -> [CGWindowID] { itemWindows().map(\.windowID) }

    /// Same place and about the same size: a stale frame can land on another item, but rarely on one
    /// of its width. Control Center's elements are up to 16 pt narrower than their windows.
    private nonisolated static func matches(_ ax: AXItem, _ window: WindowInfo) -> Bool {
        abs(ax.frame.midX - window.frame.midX) < max(4, min(window.frame.width, 60) / 2)
            && abs(ax.frame.midY - window.frame.midY) < 8 && abs(ax.frame.width - window.frame.width) <= 20
    }

    private nonisolated static func mirror(_ windows: [WindowInfo], display: DisplayInfo, reference: [MenuBarItem],
                                           appsByPID: [pid_t: AppRef]) -> [MenuBarItem] {
        let pairs = mirrorPairs(windows.map { ($0.title, $0.frame.width) }, reference: reference)
        var ignored = 0
        let byTitle = resolve(windows, display: display, axItems: [], appsByPID: appsByPID, unmatched: &ignored)
        return zip(windows, zip(pairs, byTitle)).map { w, found in
            guard let ref = found.0 else { return found.1 }
            return MenuBarItem(identity: ref.identity, windowID: w.windowID, appPID: ref.appPID, windowOwnerPID: w.ownerPID,
                               displayID: display.id, frame: w.frame, displayName: ref.displayName,
                               isOnScreen: w.frame.maxX > display.bounds.minX, aliases: ref.aliases)
        }
    }

    /// The active bar's item for each window of another display's bar. The bars are not identical:
    /// Live Activities only exist on the active one, and Control Center's temporary modules can sit
    /// elsewhere. On macOS 26 these windows are titled with the app's bundle ID, or nothing for
    /// Control Center's.
    nonisolated static func mirrorPairs(_ windows: [(title: String?, width: CGFloat)], reference: [MenuBarItem]) -> [MenuBarItem?] {
        var left = reference
        return windows.map { title, width in
            let bundleID = title.flatMap(looksLikeBundleID)
            guard let index = left.firstIndex(where: { ref in
                abs(ref.frame.width - width) < 2 && (bundleID == nil || ref.identity.namespace == bundleID)
                    && (title?.isEmpty != true || ref.identity.namespace == "com.apple.controlcenter")
            }) else { return nil }
            return left.remove(at: index)
        }
    }

    /// Returns the string if it looks like a reverse-DNS bundle identifier.
    nonisolated static func looksLikeBundleID(_ s: String) -> String? {
        let parts = s.split(separator: ".")
        return parts.count >= 3 && !s.contains(" ") ? s : nil
    }
}
