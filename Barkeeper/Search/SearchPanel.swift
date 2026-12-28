import AppKit
import SwiftUI

/// Borderless panel that can take the keyboard without activating Barkeeper, so the app in front
/// stays in front.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Finds a menu bar item by name and opens its menu.
@MainActor
final class SearchPanel: NSObject, NSWindowDelegate {
    struct Entry: Identifiable {
        let item: MenuBarItem
        let image: NSImage?
        let appName: String?
        let section: MenuBarSection?
        var id: CGWindowID { item.windowID }
    }

    private var panel: NSPanel?
    private var keyMonitor: Any?
    private let model = SearchModel()
    var onSelect: ((MenuBarItem, MouseButton) -> Void)?

    static let width: CGFloat = 520

    var isVisible: Bool { panel != nil }

    /// `itemAppearance`: how the menu bar draws its icons, so their images stay readable here.
    func show(itemAppearance: NSAppearance?) {
        close()
        model.reset(itemAppearance: itemAppearance)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let height: CGFloat = 372
        let frame = NSRect(x: visible.midX - Self.width / 2, y: visible.maxY - visible.height * 0.18 - height,
                           width: Self.width, height: height)
        let panel = KeyPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: SearchView(model: model) { [weak self] in self?.choose($0, button: .left) })
        panel.delegate = self
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    func load(_ entries: [Entry]) {
        guard isVisible else { return }
        model.load(entries)
    }

    func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        let old = panel
        panel = nil
        old?.delegate = nil
        old?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// Returns true when the key was used.
    private func handle(_ event: NSEvent) -> Bool {
        // Leave Return and the arrows to an input method that is composing text.
        guard event.window === panel, (panel?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        switch event.keyCode {
        case 53: close()
        case 125: model.move(1)
        case 126: model.move(-1)
        case 36, 76:
            if let entry = model.selected { choose(entry, button: event.modifierFlags.contains(.option) ? .right : .left) }
        default: return false
        }
        return true
    }

    private func choose(_ entry: Entry, button: MouseButton) {
        close()
        onSelect?(entry.item, button)
    }
}

@MainActor
final class SearchModel: ObservableObject {
    @Published var query = "" { didSet { update() } }
    @Published private(set) var results: [SearchPanel.Entry] = []
    @Published private(set) var selection = 0
    @Published private(set) var isLoading = true
    private(set) var itemAppearance: NSAppearance?
    private var entries: [SearchPanel.Entry] = []

    var selected: SearchPanel.Entry? { results.indices.contains(selection) ? results[selection] : nil }

    func reset(itemAppearance: NSAppearance?) {
        self.itemAppearance = itemAppearance
        entries = []
        isLoading = true
        query = ""
    }

    func load(_ entries: [SearchPanel.Entry]) {
        self.entries = entries
        isLoading = false
        update()
    }

    func move(_ step: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + step + results.count) % results.count
    }

    private func update() {
        results = ItemSearch.rank(query, in: entries) { [$0.item.displayName, $0.appName ?? ""] + $0.item.aliases }
        selection = 0
    }
}

struct SearchView: View {
    @ObservedObject var model: SearchModel
    let choose: (SearchPanel.Entry) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 18)).foregroundStyle(.secondary)
                TextField(L("Search menu bar items"), text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .focused($focused)
            }
            .padding(.horizontal, 18)
            .frame(height: 56)
            Divider()
            if model.results.isEmpty {
                Group {
                    if model.isLoading { ProgressView().controlSize(.small) } else { Text(L("No items found")) }
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) { index, entry in
                                Button { choose(entry) } label: {
                                    SearchRow(entry: entry, isSelected: index == model.selection, itemAppearance: model.itemAppearance)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(index == model.selection ? .isSelected : [])
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: model.selection) { _, _ in
                        if let id = model.selected?.id { proxy.scrollTo(id) }
                    }
                }
            }
            Divider()
            HStack(spacing: 14) {
                Text(L("↩ Open"))
                Text(L("⌥↩ Right-click"))
                Spacer()
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .frame(height: 28)
        }
        .panelBackground(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onAppear { focused = true }
    }
}

private struct SearchRow: View {
    let entry: SearchPanel.Entry
    let isSelected: Bool
    let itemAppearance: NSAppearance?

    var body: some View {
        HStack(spacing: 12) {
            ItemImage(image: entry.image, appearance: itemAppearance)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.item.displayName).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let app = entry.appName, app != entry.item.displayName {
                    Text(app).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let section = entry.section {
                Text(L(section.title)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(isSelected ? Color.accentColor.opacity(0.28) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// An item's captured image on a chip as light or dark as the menu bar it was drawn for.
private struct ItemImage: View {
    let image: NSImage?
    let appearance: NSAppearance?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(maxHeight: 22)
            } else {
                Image(systemName: "questionmark.square.dashed").foregroundStyle(.secondary)
            }
        }
        .frame(width: 60, height: 26)
        .background(appearance.isDark ? Color(white: 0.16) : Color(white: 0.94), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }
}
