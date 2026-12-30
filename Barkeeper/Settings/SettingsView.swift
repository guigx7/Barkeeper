import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, layout, bar, gestures, shortcuts, awake, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .layout: "Menu Bar Layout"
        case .bar: "Barkeeper Bar"
        case .gestures: "Gestures"
        case .shortcuts: "Shortcuts"
        case .awake: "Keep Awake"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .layout: "menubar.rectangle"
        case .bar: "rectangle.topthird.inset.filled"
        case .gestures: "cursorarrow.motionlines"
        case .shortcuts: "keyboard"
        case .awake: "cup.and.saucer"
        case .about: "info.circle"
        }
    }

    /// Words the sidebar search matches besides the title.
    var keywords: [String] {
        switch self {
        case .general: ["login", "start", "rehide", "hide", "option", "shift", "backup", "export", "import", "update"]
        case .appearance: ["icon", "bee", "symbol"]
        case .bar: ["notch", "below", "hidden"]
        case .gestures: ["hover", "click", "scroll", "swipe", "desktop", "space", "mission control", "expose", "exposé",
                         "show desktop", "right click", "middle click", "actions", "delay"]
        case .shortcuts: ["keyboard", "hotkey", "keys", "search", "group"]
        case .layout: ["items", "hidden", "always hidden", "shown", "drag", "spacer", "group", "organize", "profile", "focus", "display", "automatic"]
        case .awake: ["sleep", "awake", "screen", "display", "lid", "battery", "color", "timer"]
        case .about: ["version", "website", "support", "feedback", "logs", "debug", "quit"]
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let localized = L("keywords.\(rawValue)") // the translation adds its own words
        return q.isEmpty || L(title).lowercased().contains(q) || keywords.contains { $0.contains(q) }
            || (!localized.hasPrefix("keywords.") && localized.contains(q))
    }

    static let sections: [(title: String, pages: [SettingsPage])] = [
        ("Settings", [.general, .appearance, .layout, .bar, .gestures, .shortcuts]),
        ("Tools", [.awake]),
        ("App", [.about]),
    ]
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage = {
        // Debug: `--settings-page <page>`.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--settings-page"), i + 1 < args.count, let p = SettingsPage(rawValue: args[i + 1]) {
            return p
        }
        return .layout
    }()
}

struct SettingsView: View {
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject var layout: LayoutModel
    @ObservedObject var prefs: Preferences
    @State private var search = ""

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { navigation.page }, set: { if let p = $0 { navigation.page = p } })) {
                ForEach(SettingsPage.sections, id: \.title) { section in
                    let pages = section.pages.filter { $0.matches(search) }
                    if !pages.isEmpty {
                        Section(L(section.title)) {
                            ForEach(pages) { page in
                                Label(L(page.title), systemImage: page.symbol).tag(page)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "Search settings")
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            ScrollView {
                Group {
                    switch navigation.page {
                    case .general: GeneralView(prefs: prefs, updater: AppServices.shared.updater)
                    case .appearance: AppearanceView(prefs: prefs)
                    case .bar: BarView(prefs: prefs)
                    case .gestures: GesturesView(prefs: prefs)
                    case .shortcuts: ShortcutsView(prefs: prefs, hotKeys: AppServices.shared.hotKeys, groups: AppServices.shared.groups)
                    case .layout: MenuBarLayoutView(model: layout, profiles: AppServices.shared.profiles, prefs: prefs)
                    case .awake: KeepAwakeView(prefs: prefs, lid: AppServices.shared.lid) { AppServices.shared.setLidClosed($0) }
                    case .about: AboutView()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .toolbar {
                if navigation.page == .layout {
                    ToolbarItem(placement: .primaryAction) {
                        Button { Task { await layout.refresh() } } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .help("Reload menu bar items")
                    }
                }
            }
            .navigationTitle("Barkeeper Settings")
        }
        .task(id: navigation.page) {
            if navigation.page == .layout { await layout.refresh() }
        }
    }
}
