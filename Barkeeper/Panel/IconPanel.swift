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

    var isVisible: Bool { panel != nil }

    /// Below the icon and centered on it, moved sideways to fit the screen.
    static func frame(size: NSSize, anchor: NSRect, visible: NSRect) -> NSRect {
        let x = max(visible.minX + margin, min(anchor.midX - size.width / 2, visible.maxX - margin - size.width))
        return NSRect(x: x, y: anchor.minY - gap - size.height, width: size.width, height: size.height)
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
        panel.hasShadow = true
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
    }

    func windowDidResignKey(_ notification: Notification) {
        // A menu or popover opened from the panel takes the keyboard for a while.
        if panel?.childWindows?.isEmpty == false { return }
        closeUnlessOnIcon()
    }

    private func closeUnlessOnIcon() {
        if !anchor.contains(NSEvent.mouseLocation) { close() }
    }

    private func resize(height: CGFloat, screen: NSScreen) {
        guard let panel, height > 0, abs(panel.frame.height - height) > 0.5 else { return }
        panel.setFrame(Self.frame(size: NSSize(width: Self.width, height: height), anchor: anchor, visible: screen.visibleFrame),
                       display: true)
    }
}
