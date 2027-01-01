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
    private func renderOnScreen<V: View>(_ name: String, width: CGFloat, height: CGFloat, dark: Bool, _ view: V, wait: TimeInterval = 0.6) throws {
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        RunLoop.main.run(until: .now + wait)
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

    func testIconPanel() throws {
        Bundle.swapStrings()
        defer { Bundle.swapStrings() }
        let awake = KeepAwake(power: FakePower(), prefs: .shared)
        let lid = LidGuard(power: FakeLid(authorized: true), prefs: .shared, defaults: UserDefaults(suiteName: "BarkeeperTests.snapshot")!)
        defer { awake.stop() }
        for active in [false, true] {
            if active { awake.start(.minutes(60)) }
            for dark in [true, false] {
                let name = "icon-panel-\(active ? "on" : "off")-\(dark ? "dark" : "light")"
                try renderOnScreen(name, width: 320, height: 420, dark: dark,
                                   IconPanelView(profiles: ProfileStore(), awake: awake, lid: lid, monitor: Monitor(), prefs: .shared, actions: IconPanelActions())
                                       .frame(maxHeight: .infinity, alignment: .top))
            }
        }
        for dark in [true, false] {
            try render("until-\(dark ? "dark" : "light")", width: 260, dark: dark, UntilPicker { _ in })
            try render("keep-awake-\(dark ? "dark" : "light")", width: 640, dark: dark, KeepAwakeView(prefs: .shared, lid: lid) { _ in }.padding(20))
        }
    }

    /// The monitoring tabs with this Mac's numbers, after a few readings.
    func testMonitorSystem() throws { try monitorTabs([(.system, .cpu, 780), (.system, nil, 640)]) }
    func testMonitorNetwork() throws { try monitorTabs([(.network, nil, 600)]) }
    func testMonitorEnergy() throws { try monitorTabs([(.energy, .energy, 620)]) }

    private func monitorTabs(_ cases: [(IconPanelTab, AppList?, CGFloat)]) throws {
        Bundle.swapStrings()
        defer { Bundle.swapStrings() }
        let awake = KeepAwake(power: FakePower(), prefs: .shared)
        let lid = LidGuard(power: FakeLid(authorized: true), prefs: .shared, defaults: UserDefaults(suiteName: "BarkeeperTests.snapshot")!)
        for (tab, list, height) in cases {
            let monitor = Monitor(interval: .milliseconds(300))
            defer { monitor.close() }
            monitor.show(tab)
            RunLoop.main.run(until: .now + 0.2)
            for dark in list == nil && tab == .system ? [true] : [true, false] {
                let view = IconPanelView(profiles: ProfileStore(), awake: awake, lid: lid, monitor: monitor, prefs: .shared,
                                         actions: IconPanelActions(), contentLimit: list == nil && tab == .system ? 300 : .infinity, tab: tab)
                    .onAppear { DispatchQueue.main.async { if let list, monitor.list == nil { monitor.toggle(list) } } }
                    .frame(width: 320)
                try renderOnScreen("monitor-\(tab)-\(list == nil ? "closed" : "open")-\(dark ? "dark" : "light")", width: 320, height: height, dark: dark,
                                   view.frame(maxHeight: .infinity, alignment: .top), wait: 4)
            }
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

    /// More items than fit: the strip scrolls, starting at the right end.
    func testCrowdedLayout() throws {
        let hidden = (0..<30).map { LayoutEntry(item: item($0, "item \($0)"), image: symbol("\($0).circle", .white)) }
        let shown = (30..<33).map { LayoutEntry(item: item($0, "item \($0)"), image: symbol("\($0).circle", .white)) }
        let layout = LayoutModel(services: nil, entries: [.hidden: hidden, .shown: shown], status: .organized)
        try render("layout-crowded", width: 640, dark: true,
                   MenuBarLayoutView(model: layout, profiles: ProfileStore(), prefs: .shared).padding(20))
    }

    /// The README images: the real pages, with sample items instead of someone's menu bar.
    func testReadmeImages() throws {
        func entries(_ symbols: [String], from first: Int) -> [LayoutEntry] {
            symbols.enumerated().map { LayoutEntry(item: item(first + $0, $1), image: symbol($1, .white)) }
        }
        let layout = LayoutModel(services: nil, entries: [
            .shown: entries(["wifi", "speaker.wave.2.fill", "battery.100", "switch.2"], from: 0),
            .hidden: entries(["cloud.fill", "doc.on.clipboard", "key.fill", "cup.and.saucer.fill", "music.note"], from: 10),
            .alwaysHidden: entries(["printer.fill", "externaldrive.fill"], from: 20),
        ], status: .organized)
        let prefs = Preferences.shared
        try renderSettings("settings-layout", .layout, height: 940,
                           MenuBarLayoutView(model: layout, profiles: ProfileStore(), prefs: prefs))
        try renderSettings("settings-general", .general, height: 720, GeneralView(prefs: prefs, updater: Updater()))
        try renderSettings("settings-shortcuts", .shortcuts, height: 480,
                           ShortcutsView(prefs: prefs, hotKeys: HotKeyCenter(), groups: GroupStore()))
    }

    /// A page inside a copy of the settings window; `SettingsView` itself needs the running services.
    private func renderSettings<V: View>(_ name: String, _ page: SettingsPage, height: CGFloat, _ view: V) throws {
        let window = ActiveLookingWindow(contentRect: NSRect(x: 40, y: 40, width: 860, height: height),
                                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                         backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = "Barkeeper Settings"
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.level = .floating
        let hosting = NSHostingController(rootView: NavigationSplitView {
            List(selection: .constant(Optional(page))) {
                ForEach(SettingsPage.sections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.pages) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                }
            }
            .searchable(text: .constant(""), placement: .sidebar, prompt: "Search settings")
            .navigationSplitViewColumnWidth(210)
        } detail: {
            ScrollView { view.padding(.horizontal, 24).padding(.vertical, 18).frame(maxWidth: 680) }
                .scrollIndicators(.never)
                .navigationTitle("Barkeeper Settings")
        }
        .environment(\.controlActiveState, .key))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 860, height: height))
        window.orderFrontRegardless()
        RunLoop.main.run(until: .now + 1)
        defer { window.orderOut(nil) }
        let image = try XCTUnwrap(ScreenCapture.cgImage(windowID: CGWindowID(window.windowNumber)))
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: directory.appendingPathComponent("\(name).png"))
    }
}

/// Draws its controls as an active window does, without taking the focus from the user.
private final class ActiveLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
