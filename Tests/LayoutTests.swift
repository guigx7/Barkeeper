import XCTest

final class LayoutTests: XCTestCase {
    private func id(_ name: String) -> ItemIdentity { ItemIdentity(namespace: "app.\(name)", name: name) }
    private func layout(shown: [String] = [], hidden: [String] = [], always: [String] = []) -> SavedLayout {
        SavedLayout(sections: [.shown: shown.map(id), .hidden: hidden.map(id), .alwaysHidden: always.map(id)])
    }

    func testMatchesIgnoresItemsThatAreNotRunningOrNotSaved() {
        let saved = layout(shown: ["a", "b", "c"], hidden: ["d"])
        XCTAssertTrue(saved.matches(layout(shown: ["a", "c"], hidden: ["d"])))
        XCTAssertTrue(saved.matches(layout(shown: ["a", "new", "b", "c"], hidden: ["d"])))
    }

    func testMatchesDetectsWrongOrderAndSection() {
        let saved = layout(shown: ["a", "b"], hidden: ["c"])
        XCTAssertFalse(saved.matches(layout(shown: ["b", "a"], hidden: ["c"])))
        XCTAssertFalse(saved.matches(layout(shown: ["a", "b", "c"])))
    }

    func testKeepingAbsentPutsClosedAppsBackAfterTheirNeighbour() {
        let old = layout(shown: ["a", "closed", "b"], hidden: ["first", "c"])
        let result = layout(shown: ["b", "a"], hidden: ["c"]).keepingAbsent(from: old)
        XCTAssertEqual(result[.shown], ["b", "a", "closed"].map(id))
        XCTAssertEqual(result[.hidden], ["first", "c"].map(id))
    }

    func testKeepingAbsentNeverDuplicatesAMovedItem() {
        let result = layout(hidden: ["a"]).keepingAbsent(from: layout(shown: ["a"]))
        XCTAssertEqual(result[.shown], [])
        XCTAssertEqual(result[.hidden], [id("a")])
    }

    func testSurvivesEncoding() throws {
        let saved = layout(shown: ["a"], hidden: ["b"], always: ["c"])
        XCTAssertEqual(try JSONDecoder().decode(SavedLayout.self, from: JSONEncoder().encode(saved)), saved)
    }
}
