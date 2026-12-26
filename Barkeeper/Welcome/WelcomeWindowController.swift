import AppKit
import SwiftUI

@MainActor
final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private static let doneKey = "welcomeTourDone"

    /// Nobody has used Barkeeper on this Mac yet. Ask before creating the services, which record items.
    static var isFirstRun: Bool {
        let defaults = UserDefaults.standard
        return !defaults.bool(forKey: doneKey) && defaults.object(forKey: "knownItems") == nil
            && defaults.object(forKey: ProfileStore.key) == nil && defaults.object(forKey: "savedLayout") == nil
    }

    init(permissions: PermissionsModel, services: AppServices) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = L("Welcome to Barkeeper")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: WelcomeView(permissions: permissions, layout: services.layout, prefs: services.prefs) { [weak self] in self?.close() })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
    }
}
