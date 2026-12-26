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

final class VisibilityTests: XCTestCase {
    func testMovesOnlyWhatChangesAndLeavesBarkeeperItemsAlone() {
        func id(_ n: String) -> ItemIdentity { ItemIdentity(namespace: "app", name: n) }
        let layout = SavedLayout(sections: [.shown: ["a", "spacer", "b"].map(id), .hidden: ["c", "d"].map(id), .alwaysHidden: ["e"].map(id)])
        let result = layout.settingVisible(Set(["b", "d"].map(id)), among: Set(["a", "b", "c", "d", "e"].map(id)))
        XCTAssertEqual(result[.shown], ["d", "spacer", "b"].map(id))
        XCTAssertEqual(result[.hidden], ["c", "a"].map(id))
        XCTAssertEqual(result[.alwaysHidden], ["e"].map(id))
    }
}
