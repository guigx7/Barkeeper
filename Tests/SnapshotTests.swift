import AppKit
import ObjectiveC
import SwiftUI
import XCTest

/// Portuguese texts, read from the source tree: the test runner's bundle has no translations.
private let portuguese: [String: String] = {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Barkeeper/Resources/pt-BR.lproj/Localizable.strings")
    return NSDictionary(contentsOf: file) as? [String: String] ?? [:]
}()

private extension Bundle {
    @objc func snapshotString(forKey key: String, value: String?, table: String?) -> String { portuguese[key] ?? value ?? key }

    static func swapStrings() {
        method_exchangeImplementations(class_getInstanceMethod(Bundle.self, #selector(localizedString(forKey:value:table:)))!,
                                       class_getInstanceMethod(Bundle.self, #selector(snapshotString(forKey:value:table:)))!)
    }
}

/// Renders screens to PNG files for a visual check. Only runs with `TEST_RUNNER_SNAPSHOT_DIR` set.
@MainActor
final class SnapshotTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { throw XCTSkip("SNAPSHOT_DIR not set") }
        directory = URL(fileURLWithPath: path)
    }

    private func render<V: View>(_ name: String, width: CGFloat, height: CGFloat? = nil, dark: Bool, _ view: V) throws {
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: width, height: height ?? 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let hosting = NSHostingView(rootView: view.frame(width: width).background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = hosting
        window.setContentSize(NSSize(width: width, height: height ?? hosting.fittingSize.height))
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.2)
        let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
    }

    /// Liquid Glass only draws in a window on screen: shows it for a moment and captures that window.
    private func renderOnScreen<V: View>(_ name: String, width: CGFloat, height: CGFloat, dark: Bool, _ view: V) throws {
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        RunLoop.main.run(until: .now + 0.6)
        defer { window.orderOut(nil) }
        let image = try XCTUnwrap(ScreenCapture.cgImage(windowID: CGWindowID(window.windowNumber)))
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: directory.appendingPathComponent("\(name).png"))
    }

    private func symbol(_ name: String, _ color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular).applying(.init(paletteColors: [color])))
    }

    private func item(_ index: Int, _ name: String) -> MenuBarItem {
        MenuBarItem(identity: ItemIdentity(namespace: "app", name: name), windowID: CGWindowID(index + 1), appPID: nil,
                    windowOwnerPID: 0, displayID: 0, frame: CGRect(x: 0, y: 0, width: 34, height: 24), displayName: name, isOnScreen: true)
    }

    func testSettingsPages() throws {
        let prefs = Preferences.shared
        Bundle.swapStrings()
        defer { Bundle.swapStrings() }
        try render("general", width: 640, dark: true, GeneralView(prefs: prefs, updater: Updater()).padding(20))
        try render("appearance", width: 640, dark: false, AppearanceView(prefs: prefs).padding(20))
        try render("bar", width: 640, dark: true, BarView(prefs: prefs).padding(20))
        try render("gestures", width: 640, dark: true, GesturesView(prefs: prefs).padding(20))
        try render("shortcuts", width: 640, dark: true, ShortcutsView(prefs: prefs, hotKeys: HotKeyCenter(), groups: GroupStore()).padding(20))
        try render("profile", width: 640, dark: true, ProfileCard(profiles: ProfileStore()).padding(20))
    }

    func testPanels() throws {
        let names = ["wifi", "battery.100", "speaker.wave.2", "bell", "cloud", "lock", "bolt"]
        for dark in [true, false] {
            let color: NSColor = dark ? .white : .black
            let bar = names.enumerated().map { BarPanel.Entry(item: item($0, $1), image: symbol($1, color)) }
            let rows = BarRows.split(bar.map(\.width), limit: 140)
            try renderOnScreen("panel-\(dark ? "dark" : "light")", width: 160, height: CGFloat(rows.count) * 30, dark: dark,
                       BarPanelView(entries: bar, rows: rows, rowHeight: 30, selection: BarSelection(index: 1)) { _, _ in })
            let model = SearchModel()
            model.reset(itemAppearance: NSAppearance(named: dark ? .darkAqua : .aqua))
            model.load(names.enumerated().map {
                SearchPanel.Entry(item: item($0, $1), image: symbol($1, color), appName: "Some App", section: .hidden)
            })
            try renderOnScreen("search-\(dark ? "dark" : "light")", width: 520, height: 372, dark: dark, SearchView(model: model) { _ in })
        }
    }

    /// The welcome tour without services: only the steps that don't read the menu bar.
    func testWelcome() throws {
        Bundle.swapStrings()
        defer { Bundle.swapStrings() }
        for step in [WelcomeView.Step.intro, .permissions, .ready] {
            try render("welcome-\(step)", width: 540, height: 500, dark: step != .intro,
                       WelcomeView(permissions: PermissionsModel(), layout: LayoutModel(services: nil), prefs: .shared, step: step) {})
        }
    }
}
