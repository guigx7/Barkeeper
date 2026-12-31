import AppKit
import SwiftUI

/// The panel a right click on the Barkeeper icon opens.
@MainActor
final class IconPanel: NSObject, NSWindowDelegate {
    static let width: CGFloat = 320
    private static let margin: CGFloat = 8
    private static let gap: CGFloat = 6

    private var panel: NSPanel?
    private var outsideMonitor: Any?
    private var keyMonitor: Any?
    /// The icon, in AppKit coordinates. Clicks there are the icon's to handle, or the click that
    /// closes the panel would open it again.
    private var anchor = NSRect.zero

    /// Runs every time the panel closes, however it closed.
    var onClose: () -> Void = {}
    /// Height of everything around a tab's content.
    static let chromeHeight: CGFloat = 150

    var isVisible: Bool { panel != nil }

    /// Below the icon and centered on it, moved sideways and shortened to fit the screen.
    static func frame(size: NSSize, anchor: NSRect, visible: NSRect) -> NSRect {
        let x = max(visible.minX + margin, min(anchor.midX - size.width / 2, visible.maxX - margin - size.width))
        let top = anchor.minY - gap
        let height = min(size.height, top - visible.minY - margin)
        return NSRect(x: x, y: top - height, width: size.width, height: height)
    }

    /// A pointer pushed against the top of the screen is on the icon's edge, which `contains` leaves out.
    static func isOnIcon(_ point: NSPoint, _ icon: NSRect) -> Bool { NSMouseInRect(point, icon, false) }

    /// The icon, or the menu bar under the pointer when macOS doesn't tell where the icon is.
    static func anchor(icon: NSRect?, mouse: NSPoint, screen: NSRect, barHeight: CGFloat) -> NSRect {
        icon ?? NSRect(x: mouse.x - 12, y: screen.maxY - barHeight, width: 24, height: barHeight)
    }

    func toggle<Content: View>(anchor: NSRect, screen: NSScreen, content: Content) {
        if isVisible {
            close()
            return
        }
        self.anchor = anchor
        let hosting = NSHostingView(rootView: content.frame(width: Self.width).onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: { [weak self] in self?.resize(height: $0, screen: screen) })
        hosting.sizingOptions = []
        let frame = Self.frame(size: NSSize(width: Self.width, height: hosting.fittingSize.height), anchor: anchor,
                               visible: screen.visibleFrame)
        let panel = KeyPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // Liquid Glass has its own shadow; the window's would outline a square around it.
        if #available(macOS 26.0, *) { panel.hasShadow = false } else { panel.hasShadow = true }
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = hosting
        panel.delegate = self
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeUnlessOnIcon() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel, event.keyCode == 53 else { return false }
                self.close()
                return true
            } ? nil : event
        }
    }

    func close() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        outsideMonitor = nil
        keyMonitor = nil
        let old = panel
        panel = nil
        old?.delegate = nil
        old?.orderOut(nil)
        if old != nil { onClose() }
    }

    func windowDidResignKey(_ notification: Notification) {
        // A menu or popover opened from the panel takes the keyboard for a while.
        if panel?.childWindows?.isEmpty == false { return }
        // The pointer may just be resting on the icon: only a click there is the icon's to handle.
        if NSEvent.pressedMouseButtons == 0 { close() } else { closeUnlessOnIcon() }
    }

    private func closeUnlessOnIcon() {
        if !Self.isOnIcon(NSEvent.mouseLocation, anchor) { close() }
    }

    private func resize(height: CGFloat, screen: NSScreen) {
        guard let panel, height > 0 else { return }
        let frame = Self.frame(size: NSSize(width: Self.width, height: height), anchor: anchor, visible: screen.visibleFrame)
        if abs(panel.frame.height - frame.height) > 0.5 { panel.setFrame(frame, display: true) }
    }
}
