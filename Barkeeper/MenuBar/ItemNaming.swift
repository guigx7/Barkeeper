import AppKit
import os

/// Turns what Accessibility and the running app say about an item into a name people recognize.
enum ItemNaming {
    struct Name: Equatable, Sendable {
        let title: String
        /// Other texts that should find the item in the search.
        var aliases: [String] = []
    }

    /// `label`: the item's Accessibility text. Control Center's labels are its modules ("Sound"). For
    /// other apps it is often the description of the icon's drawing ("Grid View", "apple.passwords"),
    /// so it only names the item when the app has several to tell apart.
    static func name(label: String?, appName: String, isControlCenter: Bool, siblings: Int) -> Name {
        guard let label = label.flatMap(readable) else { return Name(title: appName) }
        if isControlCenter {
            // "Control Center, Screen Recording is in use" → "Control Center"
            let title = label.hasPrefix(appName + ",") ? appName : label
            return Name(title: title, aliases: [label, appName])
        }
        return siblings > 1 ? Name(title: label, aliases: [appName]) : Name(title: appName, aliases: [label])
    }

    /// Nil for single characters and for internal names such as `apple.passwords`.
    static func readable(_ label: String) -> String? {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 1 else { return nil }
        return text.wholeMatch(of: /[A-Za-z0-9_\-]+(?:\.[A-Za-z0-9_\-]+)+/) == nil ? text : nil
    }

    /// Name of a running app. Helpers without a Dock icon take the name of the app they belong to:
    /// `com.apple.Passwords.MenuBarExtra` → Passwords, in the user's language.
    static func appName(of app: NSRunningApplication) -> String {
        let own = app.localizedName ?? app.bundleIdentifier ?? "?"
        guard app.activationPolicy != .regular, let id = app.bundleIdentifier else { return own }
        if let cached = names.withLock({ $0[id] }) { return cached }
        let parent = parentIDs(of: id).lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
        let name = parent.map { url in
            let shown = FileManager.default.displayName(atPath: url.path)
            return shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
        } ?? own
        names.withLock { $0[id] = name }
        return name
    }

    private static let names = OSAllocatedUnfairLock(initialState: [String: String]())

    /// `com.a.b.c.d` → `com.a.b.c`, `com.a.b`. Two components name a company, not an app.
    static func parentIDs(of bundleID: String) -> [String] {
        let parts = bundleID.split(separator: ".")
        guard parts.count > 3 else { return [] }
        return (3..<parts.count).reversed().map { parts[0..<$0].joined(separator: ".") }
    }
}
