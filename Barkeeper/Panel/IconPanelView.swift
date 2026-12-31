import SwiftUI

enum IconPanelTab: String, CaseIterable, Identifiable {
    case awake, system, network, energy, bar
    var id: String { rawValue }
    var title: String {
        switch self {
        case .awake: "Awake"
        case .system: "System"
        case .network: "Network"
        case .energy: "Energy"
        case .bar: "Menu Bar"
        }
    }
    var symbol: String {
        switch self {
        case .awake: "cup.and.saucer"
        case .system: "cpu"
        case .network: "network"
        case .energy: "bolt"
        case .bar: "menubar.rectangle"
        }
    }
    var isMonitoring: Bool { self == .system || self == .network || self == .energy }
}

/// What the panel's buttons do. Each one closes the panel first.
struct IconPanelActions {
    var search: () -> Void = {}
    var settings: () -> Void = {}
    var updates: () -> Void = {}
    var permissions: () -> Void = {}
    var quit: () -> Void = {}
    var setLid: (Bool) -> Void = { _ in }
    /// Diagnostics, offered only when the panel was opened with ⌥ held.
    var debug: [(title: String, run: () -> Void)] = []
}

struct IconPanelView: View {
    let profiles: ProfileStore
    let awake: KeepAwake
    let lid: LidGuard
    let monitor: Monitor
    let prefs: Preferences
    let actions: IconPanelActions
    /// Room for the tab's content on this screen. Anything taller scrolls.
    var contentLimit: CGFloat = .infinity
    @State var tab: IconPanelTab = .awake

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            tabs
            CappedHeight(limit: contentLimit) {
                ScrollView {
                    switch tab {
                    case .awake: AwakeTab(awake: awake, lid: lid, prefs: prefs, setLid: actions.setLid)
                    case .system: SystemTab(monitor: monitor)
                    case .network: NetworkTab(monitor: monitor, prefs: prefs)
                    case .energy: EnergyTab(monitor: monitor)
                    case .bar: BarTab(profiles: profiles)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            footer
        }
        .onAppear { monitor.show(tab) }
        .onChange(of: tab) { monitor.show(tab) }
        .padding(14)
        .panelBackground(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 8) {
            IconGlyph(name: "custom.bee").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text("Barkeeper").font(.system(size: 14, weight: .bold))
            Spacer()
            Button(action: actions.search) { Image(systemName: "magnifyingglass").frame(width: 24, height: 24) }
                .help(L("Search Menu Bar Items…"))
                .accessibilityLabel(L("Search Menu Bar Items…"))
            Menu {
                Button(L("Check for Updates…"), action: actions.updates)
                Button(L("Permissions…"), action: actions.permissions)
                if !actions.debug.isEmpty {
                    Divider()
                    ForEach(actions.debug, id: \.title) { Button($0.title, action: $0.run) }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 24, height: 24)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L("More"))
        }
        .buttonStyle(.plain)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(IconPanelTab.allCases) { item in
                let selected = item == tab
                Button { tab = item } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(selected ? Color.accentColor.opacity(0.18) : Color.tileBackground,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L(item.title))
                .accessibilityLabel(L(item.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(action: actions.settings) { Label(L("Settings…"), systemImage: "gearshape") }
            Spacer()
            Button(action: actions.quit) { Label(L("Quit"), systemImage: "power") }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
}

/// Layout profiles.
private struct BarTab: View {
    @ObservedObject var profiles: ProfileStore

    var body: some View {
        SettingsCard(title: "Layout Profile") {
            // A long list scrolls, so the buttons below it stay on the screen.
            if profiles.book.profiles.count > 8 { ScrollView { list }.frame(height: 250) } else { list }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(profiles.book.profiles) { profile in
                let active = profile.id == profiles.book.activeID
                Button { profiles.select(profile.id) } label: {
                    HStack {
                        Text(profile.name).font(.system(size: 13))
                        Spacer()
                        if active { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .padding(.horizontal, Metrics.inset)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}
