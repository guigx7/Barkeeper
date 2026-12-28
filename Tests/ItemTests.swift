import AppKit
import XCTest

final class ItemNamingTests: XCTestCase {
    private func name(_ label: String?, _ app: String, controlCenter: Bool = false, siblings: Int = 1) -> ItemNaming.Name {
        ItemNaming.name(label: label, appName: app, isControlCenter: controlCenter, siblings: siblings)
    }

    func testDrawingNamesDoNotReplaceTheApp() {
        XCTAssertEqual(name("apple.passwords", "Senhas").title, "Senhas")
        XCTAssertEqual(name("Grid View", "MacICNS").title, "MacICNS")
        XCTAssertEqual(name("Grid View", "MacICNS").aliases, ["Grid View"])
        XCTAssertEqual(name(nil, "Rectangle").title, "Rectangle")
        XCTAssertEqual(name("⌘", "Rectangle").title, "Rectangle")
    }

    func testControlCenterModulesKeepTheirNames() {
        XCTAssertEqual(name("iFood", "Control Center", controlCenter: true).title, "iFood")
        XCTAssertEqual(name("Control Center, Screen Recording is in use", "Control Center", controlCenter: true).title, "Control Center")
    }

    func testSeveralItemsOfOneAppAreToldApart() {
        XCTAssertEqual(name("CPU", "iStat Menus", siblings: 3).title, "CPU")
        XCTAssertEqual(name("chart.bar", "iStat Menus", siblings: 3).title, "iStat Menus")
    }

    func testParentApps() {
        XCTAssertEqual(ItemNaming.parentIDs(of: "com.apple.Passwords.MenuBarExtra"), ["com.apple.Passwords"])
        XCTAssertEqual(ItemNaming.parentIDs(of: "com.a.b.c.d"), ["com.a.b.c", "com.a.b"])
        XCTAssertEqual(ItemNaming.parentIDs(of: "com.vorssaint.utils"), [])
    }
}

final class MirrorTests: XCTestCase {
    private func item(_ namespace: String, _ name: String, _ width: CGFloat) -> MenuBarItem {
        MenuBarItem(identity: ItemIdentity(namespace: namespace, name: name), windowID: 1, appPID: nil, windowOwnerPID: 0,
                    displayID: 0, frame: CGRect(x: 0, y: 0, width: width, height: 24), displayName: name, isOnScreen: true)
    }

    /// Bars of a real Mac: a Live Activity only on the active one, a module elsewhere on the other.
    func testBarsThatDiffer() {
        let center = "com.apple.controlcenter"
        let bar = [item("com.a.keys", "keys", 37), item(center, "food.liveActivity", 70), item(center, "video", 48),
                   item("com.a.chat", "chat", 40), item(center, "sound", 38)]
        let pairs = ItemScanner.mirrorPairs([("", 48), ("com.a.keys", 37), ("com.a.chat", 40), ("", 38)], reference: bar)
        XCTAssertEqual(pairs.map { $0?.identity.name }, ["video", "keys", "chat", "sound"])
    }

    func testDoesNotGuess() {
        let bar = [item("com.a.keys", "keys", 37)]
        XCTAssertEqual(ItemScanner.mirrorPairs([("com.a.other", 37), ("", 37), ("com.a.keys", 60)], reference: bar), [nil, nil, nil])
        // Before macOS 26 the titles are not bundle IDs.
        XCTAssertEqual(ItemScanner.mirrorPairs([("Item-0", 37)], reference: bar), bar)
    }
}

final class IconClickTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() { defaults = UserDefaults(suiteName: "BarkeeperTests.clicks") }
    override func tearDown() { defaults.removePersistentDomain(forName: "BarkeeperTests.clicks") }

    func testStartsLikeBefore() {
        let clicks = IconClick.load(from: defaults)
        XCTAssertEqual(clicks[.shift], .plain)
        XCTAssertEqual(clicks[.option], IconClick(action: .alwaysHidden, place: .automatic))
        XCTAssertEqual(clicks[.option], IconClick.Modifier.option.standard)
    }

    func testReadsTheOldSettings() {
        defaults.set(true, forKey: IconClick.legacyShiftKey)
        defaults.set("allHidden", forKey: IconClick.legacyOptionKey)
        let clicks = IconClick.load(from: defaults)
        XCTAssertEqual(clicks[.shift], IconClick(action: .all, place: .menuBar))
        XCTAssertEqual(clicks[.optionShift], IconClick(action: .all, place: .menuBar))
        XCTAssertEqual(clicks[.option], IconClick(action: .all, place: .automatic))
    }

    func testNewSettingsWin() {
        defaults.set(true, forKey: IconClick.legacyShiftKey)
        defaults.set(IconClick(action: .hidden, place: .below).rawValue, forKey: IconClick.Modifier.shift.key)
        XCTAssertEqual(IconClick.load(from: defaults)[.shift], IconClick(action: .hidden, place: .below))
        for action in IconClick.Action.allCases {
            for place in IconClick.Place.allCases {
                let click = IconClick(action: action, place: place)
                XCTAssertEqual(IconClick(rawValue: click.rawValue), click)
            }
        }
        XCTAssertNil(IconClick(rawValue: "hidden"))
    }

    func testKeysHeld() {
        XCTAssertNil(IconClick.Modifier([.command]))
        XCTAssertEqual(IconClick.Modifier([.option, .capsLock]), .option)
        XCTAssertEqual(IconClick.Modifier([.option, .shift]), .optionShift)
    }
}
