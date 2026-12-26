import AppKit
import SwiftUI

/// The Barkeeper Bar: a floating panel just below the menu bar that shows item images.
@MainActor
final class BarPanel {
    struct Entry: Identifiable {
        let item: MenuBarItem
        let image: NSImage?
        var id: CGWindowID { item.windowID }
        var width: CGFloat { max(item.frame.width, 24) }
    }

    static let gap: CGFloat = 4
    static let inset: CGFloat = 8
    private static let screenMargin: CGFloat = 6

    private var panel: NSPanel?
    private var outsideMonitor: Any?
    private var keyMonitor: Any?
    private(set) var anchorWindowID: CGWindowID?
    /// Goes up every time the panel is shown, to tell one presentation from the next.
    private(set) var presentation = 0
    var onSelect: ((MenuBarItem, MouseButton) -> Void)?
    var onClose: (() -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    /// Whether a point (CG global coordinates) is over the panel, with a small margin.
    func contains(cgPoint point: CGPoint) -> Bool {
        guard let panel, panel.isVisible else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let ns = NSPoint(x: point.x, y: primaryHeight - point.y)
        return panel.frame.insetBy(dx: -8, dy: -8).contains(ns)
    }

    /// Shows the panel under `anchor` (CG rect of the item that opened it), right edges aligned.
    ///
    /// `appearance` is the menu bar's: item images are drawn for it (white on a dark bar, black on a
    /// light one), so the panel has to match it rather than the system theme. `keyboard` takes the
    /// keyboard to pick an item with the arrows.
    func show(_ entries: [Entry], anchor: CGRect, anchorWindowID: CGWindowID?, display: DisplayInfo,
              appearance: NSAppearance?, keyboard: Bool) {
        close(animated: false)
        self.anchorWindowID = anchorWindowID
        presentation += 1
        let rowHeight = max(display.menuBarHeight, 24)
        let screen = NSScreen.screens.first { $0.displayID == display.id }
        let widths = entries.map(\.width)
        let limit = (screen?.frame.width ?? display.bounds.width) - Self.screenMargin * 2 - Self.inset * 2
        let rows = BarRows.split(widths, limit: limit)
        let width = (rows.map { widths[$0].reduce(0, +) }.max() ?? 0) + Self.inset * 2
        let height = rowHeight * CGFloat(max(rows.count, 1))
        let barBottom = Displays.appKitRect(CGRect(x: display.bounds.minX, y: display.bounds.minY,
                                                   width: display.bounds.width, height: rowHeight)).minY
        var x = Displays.appKitRect(anchor).maxX - width
        if let screen { x = min(max(x, screen.frame.minX + Self.screenMargin), screen.frame.maxX - width - Self.screenMargin) }
        let frame = NSRect(x: x, y: barBottom - Self.gap - height, width: width, height: height)

        let panel = KeyPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = !keyboard
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.appearance = appearance ?? NSAppearance(named: .darkAqua)
        let selection = BarSelection(index: keyboard ? 0 : nil)
        let view = BarPanelView(entries: entries, rows: rows, rowHeight: rowHeight, selection: selection) { [weak self] item, button in
            self?.onSelect?(item, button)
        }
        panel.contentView = NSHostingView(rootView: view)
        panel.alphaValue = 0
        if keyboard { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        self.panel = panel

        // Clicking anywhere else closes the panel.
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close(animated: true) }
        }
        if keyboard {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handle(event, entries: entries, widths: widths, rows: rows, selection: selection) ?? false
                } ? nil : event
            }
        }
    }

    /// Returns true when the key was used.
    private func handle(_ event: NSEvent, entries: [Entry], widths: [CGFloat], rows: [Range<Int>], selection: BarSelection) -> Bool {
        guard event.window === panel, !entries.isEmpty else { return false }
        let index = selection.index ?? 0
        switch event.keyCode {
        case 53: close(animated: true)
        case 123: selection.index = (index - 1 + entries.count) % entries.count
        case 124: selection.index = (index + 1) % entries.count
        case 48: selection.index = (index + (event.modifierFlags.contains(.shift) ? -1 : 1) + entries.count) % entries.count
        case 125: selection.index = BarRows.vertical(from: index, by: 1, widths: widths, rows: rows)
        case 126: selection.index = BarRows.vertical(from: index, by: -1, widths: widths, rows: rows)
        case 36, 76, 49: onSelect?(entries[index].item, event.modifierFlags.contains(.option) ? .right : .left)
        default: return false
        }
        return true
    }

    func close(animated: Bool) {
        if let m = outsideMonitor { NSEvent.removeMonitor(m) }
        outsideMonitor = nil
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        guard let panel else { return }
        self.panel = nil
        anchorWindowID = nil
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated { panel.orderOut(nil) } })
        } else {
            panel.orderOut(nil)
        }
        onClose?()
    }
}

/// The item picked with the keyboard, if the panel was opened with it.
@MainActor
final class BarSelection: ObservableObject {
    @Published var index: Int?
    init(index: Int?) { self.index = index }
}

struct BarPanelView: View {
    let entries: [BarPanel.Entry]
    let rows: [Range<Int>]
    let rowHeight: CGFloat
    @ObservedObject var selection: BarSelection
    let select: (MenuBarItem, MouseButton) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(rows, id: \.lowerBound) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { index in
                        BarPanelButton(entry: entries[index], height: rowHeight, isSelected: selection.index == index) {
                            select(entries[index].item, $0)
                        }
                    }
                }
                .frame(height: rowHeight)
            }
        }
        .padding(.horizontal, BarPanel.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Half a row high: a capsule for one row, a rounded rectangle for several.
        .panelBackground(RoundedRectangle(cornerRadius: rowHeight / 2, style: .continuous))
    }
}

private struct BarPanelButton: View {
    let entry: BarPanel.Entry
    let height: CGFloat
    let isSelected: Bool
    let action: (MouseButton) -> Void
    @State private var hovering = false

    var body: some View {
        Button { action(NSEvent.modifierFlags.contains(.control) ? .right : .left) } label: {
            Group {
                if let image = entry.image {
                    Image(nsImage: image).interpolation(.high)
                } else {
                    Image(systemName: "questionmark.square.dashed").foregroundStyle(.secondary)
                }
            }
            .frame(width: entry.width, height: height - 4)
            .background(background, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(RightClickArea { action(.right) })
        .onHover { hovering = $0 }
        .help(entry.item.displayName)
        .accessibilityLabel(entry.item.displayName)
    }

    private var background: Color {
        if isSelected { return Color.accentColor.opacity(0.45) }
        return hovering ? Color.primary.opacity(0.14) : .clear
    }
}

/// Catches right clicks and lets everything else through to the view below.
private struct RightClickArea: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.action = action }

    final class Catcher: NSView {
        var action: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            switch NSApp.currentEvent?.type {
            case .rightMouseDown, .rightMouseUp: super.hitTest(point)
            default: nil
            }
        }

        override func rightMouseDown(with event: NSEvent) {}
        override func rightMouseUp(with event: NSEvent) { action?() }
    }
}
