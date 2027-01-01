import XCTest

final class LayoutPlanTests: XCTestCase {
    private func id(_ n: Int) -> ItemIdentity { ItemIdentity(namespace: "app", name: "\(n)") }

    /// Runs the steps on a model of the bar, the way ⌘-dragging does.
    private func apply(_ steps: [LayoutPlan.Step], to layout: SavedLayout) -> SavedLayout {
        var result = layout
        for step in steps {
            for s in MenuBarSection.allCases { result[s].removeAll { $0 == step.id } }
            switch step.anchor {
            case .leftOf(let other):
                let s = result.section(of: other)!
                result[s].insert(step.id, at: result[s].firstIndex(of: other)!)
            case .rightOf(let other):
                let s = result.section(of: other)!
                result[s].insert(step.id, at: result[s].firstIndex(of: other)! + 1)
            case .edge(.shown): result[.shown].insert(step.id, at: 0)
            case .edge(let s): result[s].append(step.id)
            }
        }
        return result
    }

    private func random(_ ids: [ItemIdentity], _ rng: inout some RandomNumberGenerator) -> SavedLayout {
        var layout = SavedLayout()
        for id in ids.shuffled(using: &rng) { layout[MenuBarSection.allCases.randomElement(using: &rng)!].append(id) }
        return layout
    }

    func testReachesTheSavedLayoutFromAnyArrangement() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            let saved = random((0..<10).map(id), &rng)
            // 0–2 are not running; 10–12 are not in the layout.
            let current = random((3..<13).map(id), &rng)
            let steps = LayoutPlan.steps(from: current, to: saved, movable: Set((3..<13).map(id)))
            let result = apply(steps, to: current)
            XCTAssertTrue(saved.matches(result), "\(current) → \(saved): \(steps)")
            XCTAssertEqual(Set(MenuBarSection.allCases.flatMap { result[$0] }), Set((3..<13).map(id)))
            if saved.matches(current) { XCTAssertEqual(steps, []) }
        }
    }

    func testMovesOnlyTheItemOutOfPlace() {
        let saved = SavedLayout(sections: [.shown: [1, 2, 3, 4].map(id)])
        let steps = LayoutPlan.steps(from: SavedLayout(sections: [.shown: [2, 3, 4, 1].map(id)]), to: saved, movable: Set([1, 2, 3, 4].map(id)))
        XCTAssertEqual(steps, [.init(id: id(1), anchor: .edge(.shown))])
    }

    func testNeverUsesAnItemThatCannotMove() {
        let saved = SavedLayout(sections: [.shown: [1, 2].map(id)])
        let steps = LayoutPlan.steps(from: SavedLayout(sections: [.hidden: [1, 2].map(id)]), to: saved, movable: [id(2)])
        XCTAssertEqual(steps, [.init(id: id(2), anchor: .edge(.shown))])
    }
}

final class ProfileBookTests: XCTestCase {
    private func book() -> ProfileBook {
        var book = ProfileBook(first: LayoutProfile(name: "Default"))
        book.add(name: "Desk")
        book.setDisplay("Studio Display", for: book.activeID)
        book.add(name: "Talk")
        return book
    }
    private func id(_ name: String, _ book: ProfileBook) -> UUID { book.profiles.first { $0.name == name }!.id }

    func testNewProfileCopiesTheActiveLayout() {
        let layout = SavedLayout(sections: [.shown: [ItemIdentity(namespace: "a", name: "b")]])
        var book = ProfileBook(first: LayoutProfile(name: "Default", layout: layout))
        book.add(name: "Copy")
        XCTAssertEqual(book.active.name, "Copy")
        XCTAssertEqual(book.active.layout, layout)
    }

    func testSavesALayoutInItsOwnProfileAfterASwitch() {
        var book = book()
        let desk = id("Desk", book), before = book.active.layout
        let layout = SavedLayout(sections: [.shown: [ItemIdentity(namespace: "a", name: "b")]])
        book.setLayout(layout, for: desk)
        XCTAssertEqual(book.profiles.first { $0.id == desk }?.layout, layout)
        XCTAssertEqual(book.active.name, "Talk")
        XCTAssertEqual(book.active.layout, before)
    }

    func testDisplayRules() {
        var book = book()
        book.displaysChanged(["Built-in", "Studio Display"])
        XCTAssertEqual(book.active.name, "Desk")
        book.displaysChanged(["Built-in"])
        XCTAssertEqual(book.active.name, "Default")
        // A profile picked by hand is not replaced when an unrelated display comes or goes.
        book.select(id("Talk", book))
        book.displaysChanged(["Built-in", "TV"])
        XCTAssertEqual(book.active.name, "Talk")
    }

    func testFocusReturnsToThePreviousProfile() {
        var book = book()
        book.select(id("Default", book))
        book.focusChanged(to: id("Talk", book))
        XCTAssertEqual(book.active.name, "Talk")
        // The display arrives during the Focus: used once it ends.
        book.displaysChanged(["Studio Display"])
        XCTAssertEqual(book.active.name, "Talk")
        book.focusChanged(to: nil)
        XCTAssertEqual(book.active.name, "Desk")
        book.focusChanged(to: nil)
        XCTAssertEqual(book.active.name, "Desk")
    }

    func testDisplayBelongsToOneProfile() {
        var book = book()
        book.setDisplay("Studio Display", for: id("Talk", book))
        XCTAssertEqual(book.profiles.filter { $0.displayName != nil }.map(\.name), ["Talk"])
        book.setDisplay(nil, for: id("Default", book))
        XCTAssertEqual(book.profiles.filter { $0.displayName != nil }.map(\.name), ["Talk"])
    }

    func testRemoving() {
        var book = book()
        book.remove(book.activeID)
        XCTAssertEqual(book.active.name, "Default")
        book.remove(id("Desk", book))
        book.remove(book.activeID)
        XCTAssertEqual(book.profiles.count, 1)
        XCTAssertTrue(book.isValid)
    }
}
