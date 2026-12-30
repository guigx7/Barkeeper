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
}
