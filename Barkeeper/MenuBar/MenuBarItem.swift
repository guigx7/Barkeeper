import AppKit

/// Stable identity of a menu bar item across launches: owning app + item name within that app.
struct ItemIdentity: Hashable, Codable, Sendable, CustomStringConvertible {
    /// Bundle ID of the owning app (e.g. `com.apple.controlcenter`), or the process name if unknown.
    let namespace: String
    /// Item name inside the app: autosave name, AX identifier, or `#<index>` as last resort.
    let name: String

    var description: String { "\(namespace)/\(name)" }
}

struct MenuBarItem: Identifiable, Hashable, Sendable {
    var id: CGWindowID { windowID }

    let identity: ItemIdentity
    let windowID: CGWindowID
    /// PID of the app that owns the item (not the window owner; on macOS 26 windows belong to Control Center).
    let appPID: pid_t?
    let windowOwnerPID: pid_t
    let displayID: CGDirectDisplayID
    /// CG global coordinates.
    let frame: CGRect
    /// Human readable name for UI and logs.
    let displayName: String
    let isOnScreen: Bool
    /// Other texts that find the item in the search.
    var aliases: [String] = []

    func at(_ frame: CGRect, isOnScreen: Bool) -> MenuBarItem {
        MenuBarItem(identity: identity, windowID: windowID, appPID: appPID, windowOwnerPID: windowOwnerPID,
                    displayID: displayID, frame: frame, displayName: displayName, isOnScreen: isOnScreen, aliases: aliases)
    }

    var isBarkeeper: Bool { identity.namespace == Bundle.main.bundleIdentifier }

    /// Icon of the owning app, for when the item itself can't be captured.
    var appIcon: NSImage? {
        guard let pid = appPID else { return nil }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        icon?.size = NSSize(width: 18, height: 18)
        return icon
    }

    /// Items macOS does not allow to be ⌘-dragged.
    var isMovable: Bool {
        !["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter", "Clock", "BentoBox-0"].contains(identity.name)
            || identity.namespace != "com.apple.controlcenter"
    }
}

/// Items of one display's menu bar, ordered left → right (hidden items first, at negative x).
struct MenuBarSnapshot: Sendable {
    let display: DisplayInfo
    let isActive: Bool
    let items: [MenuBarItem]
}
