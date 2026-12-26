import Foundation

/// The fewest moves that turn the real arrangement into the saved one.
enum LayoutPlan {
    enum Anchor: Equatable {
        case leftOf(ItemIdentity), rightOf(ItemIdentity)
        /// Next to the Barkeeper icon (Shown) or the section's divider (Hidden, Always Hidden).
        case edge(MenuBarSection)
    }

    struct Step: Equatable {
        let id: ItemIdentity
        let anchor: Anchor
    }

    /// Steps to run in order. Items that are not running, not movable or not saved are left alone.
    static func steps(from current: SavedLayout, to saved: SavedLayout, movable: Set<ItemIdentity>) -> [Step] {
        var steps: [Step] = []
        for section in MenuBarSection.allCases {
            let wanted = saved[section].filter(movable.contains)
            let position = Dictionary(current[section].enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            let staying = longestIncreasing(wanted.compactMap { id in position[id].map { (id, $0) } })
            if section == .shown {
                // Left → right from the Barkeeper icon.
                for (i, id) in wanted.enumerated() where !staying.contains(id) {
                    steps.append(Step(id: id, anchor: i == 0 ? .edge(.shown) : .rightOf(wanted[i - 1])))
                }
            } else {
                // Right → left from the divider.
                for (i, id) in wanted.enumerated().reversed() where !staying.contains(id) {
                    steps.append(Step(id: id, anchor: i == wanted.count - 1 ? .edge(section) : .leftOf(wanted[i + 1])))
                }
            }
        }
        return steps
    }

    /// Items already in the right order among themselves: the largest set that can stay put.
    private static func longestIncreasing(_ items: [(ItemIdentity, Int)]) -> Set<ItemIdentity> {
        guard !items.isEmpty else { return [] }
        var length = [Int](repeating: 1, count: items.count)
        var previous = [Int?](repeating: nil, count: items.count)
        for i in items.indices {
            for j in 0..<i where items[j].1 < items[i].1 && length[j] + 1 > length[i] {
                length[i] = length[j] + 1
                previous[i] = j
            }
        }
        var result: Set<ItemIdentity> = []
        var at = length.indices.max { length[$0] < length[$1] }
        while let i = at {
            result.insert(items[i].0)
            at = previous[i]
        }
        return result
    }
}
