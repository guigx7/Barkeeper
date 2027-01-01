import AppKit
import ApplicationServices

/// The menu bar of macOS 27, which MenuBarAgent draws in a single window. Status items have no windows
/// there, but the agent's Accessibility tree lists every one with the process that owns it, and opens
/// them, even while they are hidden.
enum AgentBar {
    /// One thing drawn in the bar.
    struct Drawn: Sendable {
        let pid: pid_t
        let bundleID: String
        let identifier: String?
        let label: String?
        /// CG global coordinates.
        let frame: CGRect
    }

    static var isUsed: Bool { if #available(macOS 27, *) { true } else { false } }

    private static let agentID = "com.apple.MenuBarAgent"
    /// The agent's own things that are not menu bar items.
    private static let notItems = ["live-activity-pill-", "menu-bar-overflow-indicator"]

    // MARK: - Reading

    private static func agentWindows() -> [AXUIElement] {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: agentID).first else { return [] }
        return AX.children(AX.application(pid: agent.processIdentifier))
    }

    /// Calls `body` for what is drawn in the bar that has Barkeeper's icon at `iconMinX`. Never on the main
    /// thread: the agent asks Barkeeper about its own items.
    private static func read(iconMinX: CGFloat) -> [(AXUIElement, Drawn)] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for window in agentWindows() {
            let found = AX.children(window).compactMap { group -> (AXUIElement, Drawn)? in
                guard let frame = AX.frame(group), frame.width > 0, let item = item(in: group) else { return nil }
                AXUIElementSetMessagingTimeout(item, AX.messagingTimeout)
                var pid: pid_t = 0
                guard AXUIElementGetPid(item, &pid) == .success else { return nil }
                let label = [kAXDescriptionAttribute, kAXTitleAttribute].lazy
                    .compactMap { AX.attribute(item, $0, as: String.self) }.first { !$0.isEmpty }
                let identifier = AX.attribute(item, "AXIdentifier", as: String.self).flatMap { $0.isEmpty ? nil : $0 }
                let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "pid-\(pid)"
                return (item, Drawn(pid: pid, bundleID: bundleID, identifier: identifier, label: label, frame: frame))
            }
            if found.contains(where: { $0.1.pid == ownPID && abs($0.1.frame.minX - iconMinX) < 4 }) { return found }
        }
        return []
    }

    /// The first pressable element of a group; the groups only add layout.
    private static func item(in element: AXUIElement, depth: Int = 0) -> AXUIElement? {
        let role = AX.attribute(element, kAXRoleAttribute, as: String.self)
        if role == kAXMenuBarItemRole || role == kAXButtonRole { return element }
        guard depth < 4 else { return nil }
        return AX.children(element).lazy.compactMap { item(in: $0, depth: depth + 1) }.first
    }

    /// `ownMinX`: left edge of Barkeeper's items by name, from their own windows.
    static func scan(ownMinX: [String: CGFloat], alwaysHidden: Set<ItemIdentity>, displays: [DisplayInfo]) -> MenuBarSnapshot? {
        guard let iconMinX = ownMinX[ControlItems.Name.main.rawValue] else { return nil }
        let started = Date()
        let drawn = read(iconMinX: iconMinX).map(\.1)
        guard let icon = drawn.first(where: { abs($0.frame.minX - iconMinX) < 4 }),
              let display = Displays.display(forMenuBarWindow: icon.frame, in: displays) else { return nil }
        let result = snapshot(drawn, ownMinX: ownMinX, alwaysHidden: alwaysHidden, display: display) { item in
            NSRunningApplication(processIdentifier: item.pid).map(ItemNaming.appName) ?? item.bundleID
        }
        Log.menuBar.info("Scan: \(result.items.count) items from MenuBarAgent in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return result
    }

    // MARK: - Snapshot

    /// Items as the rest of Barkeeper expects them: left → right, with each section left of its divider.
    /// Hidden items are all drawn at the same place, under the divider, so theirs are made up, off screen.
    static func snapshot(_ drawn: [Drawn], ownMinX: [String: CGFloat], alwaysHidden: Set<ItemIdentity>, display: DisplayInfo,
                         appName: (Drawn) -> String) -> MenuBarSnapshot {
        let me = Bundle.main.bundleIdentifier ?? ""
        let sorted = drawn.filter { d in !notItems.contains { d.identifier?.hasPrefix($0) == true } }
            .sorted { $0.frame.minX < $1.frame.minX }
        var ownNames = ownMinX
        var indexes: [String: Int] = [:]
        let siblings = Dictionary(grouping: sorted, by: \.bundleID).mapValues(\.count)
        var items: [MenuBarItem] = []
        for d in sorted {
            let name: String
            if d.bundleID == me {
                // Closed dividers can share a place: the Hidden one is the one that is drawn.
                let order = ControlItems.Name.allCases.map(\.rawValue)
                let match = ownNames.filter { abs($0.value - d.frame.minX) < 4 }.keys
                    .min { (order.firstIndex(of: $0) ?? .max) < (order.firstIndex(of: $1) ?? .max) }
                guard let match else { continue }
                ownNames[match] = nil
                name = match
            } else {
                // macOS names unnamed items this way, and so did Barkeeper's saved layouts.
                let index = indexes[d.bundleID, default: 0]
                indexes[d.bundleID] = index + 1
                name = d.identifier ?? "Item-\(index)"
            }
            // The system's own items belonged to Control Center before; saved layouts know them so.
            let isSystem = d.bundleID == agentID
            let identity = ItemIdentity(namespace: isSystem ? "com.apple.controlcenter" : d.bundleID, name: name)
            let shown = ItemNaming.name(label: d.label, appName: appName(d), isControlCenter: isSystem, siblings: siblings[d.bundleID] ?? 1)
            items.append(MenuBarItem(identity: identity, windowID: madeUpID(identity), appPID: d.pid, windowOwnerPID: d.pid,
                                     displayID: display.id, frame: d.frame, displayName: shown.title, isOnScreen: true, aliases: shown.aliases))
        }

        func own(_ name: ControlItems.Name) -> MenuBarItem? { items.first { $0.isBarkeeper && $0.identity.name == name.rawValue } }
        guard let divider = own(.hidden) else { return MenuBarSnapshot(display: display, isActive: true, items: items) }
        let ahDivider = own(.alwaysHidden)
        let dividers = [divider.windowID, ahDivider?.windowID].compactMap { $0 }
        let hidden = items.filter { !dividers.contains($0.windowID) && $0.frame.midX < divider.frame.maxX }
        let always = hidden.filter { item in
            if let ahDivider {
                if item.frame.maxX <= ahDivider.frame.minX + 2 { return true }
                if item.frame.minX >= ahDivider.frame.maxX - 2 { return false }
            }
            return alwaysHidden.contains(item.identity)
        }
        let alwaysIDs = Set(always.map(\.windowID)), hiddenIDs = Set(hidden.map(\.windowID))
        let identity = ItemIdentity(namespace: me, name: ControlItems.Name.alwaysHidden.rawValue)
        let boundary = ahDivider ?? MenuBarItem(identity: identity, windowID: madeUpID(identity), appPID: divider.appPID,
                                                windowOwnerPID: divider.windowOwnerPID, displayID: display.id,
                                                frame: CGRect(x: 0, y: divider.frame.minY, width: 1, height: divider.frame.height),
                                                displayName: divider.displayName, isOnScreen: false)
        let left = always + [boundary] + hidden.filter { !alwaysIDs.contains($0.windowID) } + [divider]
        var x = display.bounds.minX - left.reduce(0) { $0 + $1.frame.width }
        let placed = left.map { item -> MenuBarItem in
            defer { x += item.frame.width }
            return item.at(CGRect(x: x, y: item.frame.minY, width: item.frame.width, height: item.frame.height), isOnScreen: false)
        }
        let rest = items.filter { !hiddenIDs.contains($0.windowID) && !dividers.contains($0.windowID) }
        return MenuBarSnapshot(display: display, isActive: true, items: placed + rest)
    }

    // MARK: - IDs

    /// Items are told apart by window ID everywhere: without windows, one made from the identity, in a
    /// range the WindowServer doesn't reach.
    static func madeUpID(_ identity: ItemIdentity) -> CGWindowID {
        let hash = identity.description.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return 0xF000_0000 | (hash & 0x0FFF_FFFF)
    }

    static func isMadeUp(_ id: CGWindowID) -> Bool { id >= 0xF000_0000 }

    // MARK: - Opening

    /// Opens an item where it is, hidden or not.
    static func press(_ item: MenuBarItem, iconMinX: CGFloat) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            var index = 0
            let sorted = read(iconMinX: iconMinX).sorted { $0.1.frame.minX < $1.1.frame.minX }
            for (element, d) in sorted where d.pid == item.appPID {
                let name = d.identifier ?? "Item-\(index)"
                index += 1
                guard name == item.identity.name else { continue }
                let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
                Log.platform.info("AX press through MenuBarAgent: \(result.rawValue)")
                // A timeout means the app is busy running the menu it just opened.
                return result == .success || result == .cannotComplete
            }
            return false
        }.value
    }
}
