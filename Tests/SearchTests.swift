import XCTest

final class SearchTests: XCTestCase {
    private func rank(_ query: String, _ names: [String]) -> [String] {
        ItemSearch.rank(query, in: names) { [$0] }
    }

    func testEmptyQueryKeepsEverythingInOrder() {
        XCTAssertEqual(rank("  ", ["b", "a"]), ["b", "a"])
    }

    func testStartBeatsWordBeatsInside() {
        XCTAssertEqual(rank("dock", ["Padlock dockless", "Undocked", "Docker"]), ["Docker", "Padlock dockless", "Undocked"])
    }

    func testIgnoresCaseAndAccents() {
        XCTAssertEqual(rank("audio", ["Áudio", "Wi-Fi"]), ["Áudio"])
        XCTAssertEqual(rank("WÍ-fi", ["Áudio", "Wi-Fi"]), ["Wi-Fi"])
    }

    func testAbbreviationAndSeveralWords() {
        XCTAssertEqual(rank("dkr", ["Docker", "Kraken"]), ["Docker"])
        XCTAssertEqual(rank("cc wifi", ["Control Center", "cc wifi"]), ["cc wifi"])
        XCTAssertEqual(rank("zzz", ["Docker"]), [])
    }

    func testSearchesEveryName() {
        XCTAssertEqual(ItemSearch.rank("tail", in: [["Connected", "Tailscale"], ["x", "y"]]) { $0 }, [["Connected", "Tailscale"]])
    }
}

final class BarRowsTests: XCTestCase {
    func testOneRowWhenItFits() {
        XCTAssertEqual(BarRows.split([30, 30, 40], limit: 100), [0..<3])
        XCTAssertEqual(BarRows.split([], limit: 100), [])
    }

    func testWrapsAndNeverDropsAWideItem() {
        XCTAssertEqual(BarRows.split([60, 60, 200, 30, 30], limit: 100), [0..<1, 1..<2, 2..<3, 3..<5])
    }

    func testVerticalMoveGoesToTheClosestItemOfTheNextRow() {
        // Rows are right-aligned: item 2 is above item 4.
        let widths: [CGFloat] = [30, 30, 30, 30, 30], rows = [0..<3, 3..<5]
        XCTAssertEqual(BarRows.vertical(from: 2, by: 1, widths: widths, rows: rows), 4)
        XCTAssertEqual(BarRows.vertical(from: 4, by: -1, widths: widths, rows: rows), 2)
        XCTAssertEqual(BarRows.vertical(from: 2, by: -1, widths: widths, rows: rows), 2)
    }
}

final class KeyComboTests: XCTestCase {
    func testNeedsAModifierExceptForFunctionKeys() {
        XCTAssertNil(KeyCombo(keyCode: 11, flags: []))
        XCTAssertNil(KeyCombo(keyCode: 11, flags: .shift))
        XCTAssertNotNil(KeyCombo(keyCode: 11, flags: [.command, .shift]))
        XCTAssertNotNil(KeyCombo(keyCode: 122, flags: [])) // F1
    }

    @MainActor
    func testDisplayOrdersModifiersLikeMacOS() {
        XCTAssertEqual(KeyCombo(keyCode: 49, flags: [.command, .shift, .option, .control])?.display, "⌃⌥⇧⌘Space")
        XCTAssertEqual(KeyCombo(keyCode: 11, modifiers: 0x1900).modifiers,
                       KeyCombo(keyCode: 11, flags: [.command, .option, .control])?.modifiers)
    }
}
