import AppKit
import XCTest

@MainActor
final class IconPanelTests: XCTestCase {
    func testClicksOnTheIcon() {
        XCTAssertEqual(ControlItems.action(for: .leftMouseUp, flags: []), .click)
        XCTAssertEqual(ControlItems.action(for: .leftMouseUp, flags: .option), .click)
        XCTAssertEqual(ControlItems.action(for: .leftMouseUp, flags: .control), .panel)
        XCTAssertEqual(ControlItems.action(for: .rightMouseUp, flags: []), .panel)
        XCTAssertEqual(ControlItems.action(for: .otherMouseUp, flags: []), .settings)
    }

    func testStaysOnTheIconsScreen() {
        let visible = NSRect(x: -1440, y: 0, width: 1440, height: 875)
        let size = NSSize(width: 320, height: 400)
        let right = IconPanel.frame(size: size, anchor: NSRect(x: -20, y: 875, width: 20, height: 25), visible: visible)
        XCTAssertEqual(right.maxX, -8)
        XCTAssertEqual(right.maxY, 869)
        let left = IconPanel.frame(size: size, anchor: NSRect(x: -1440, y: 875, width: 20, height: 25), visible: visible)
        XCTAssertEqual(left.minX, -1432)
        let middle = IconPanel.frame(size: size, anchor: NSRect(x: -710, y: 875, width: 20, height: 25), visible: visible)
        XCTAssertEqual(middle.midX, -700)
    }

    func testFitsAShortScreen() {
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 600)
        let frame = IconPanel.frame(size: NSSize(width: 320, height: 2000), anchor: NSRect(x: 700, y: 600, width: 20, height: 25), visible: visible)
        XCTAssertEqual(frame.maxY, 594)
        XCTAssertEqual(frame.minY, 8)
    }

    func testTheTopEdgeOfTheScreenIsStillTheIcon() {
        let icon = NSRect(x: 700, y: 875, width: 20, height: 25)
        XCTAssertTrue(IconPanel.isOnIcon(NSPoint(x: 710, y: 900), icon))
        XCTAssertFalse(IconPanel.isOnIcon(NSPoint(x: 710, y: 860), icon))
    }

    func testOpensUnderThePointerWhenTheIconIsNotFound() {
        let icon = NSRect(x: 700, y: 875, width: 20, height: 25)
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(IconPanel.anchor(icon: icon, mouse: .zero, screen: screen, barHeight: 25), icon)
        let fallback = IconPanel.anchor(icon: nil, mouse: NSPoint(x: 300, y: 890), screen: screen, barHeight: 25)
        XCTAssertEqual(fallback.midX, 300)
        XCTAssertEqual(fallback.minY, 875)
    }
}
