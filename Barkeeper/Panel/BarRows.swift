import CoreGraphics

/// Splits the Barkeeper Bar into rows when its items don't fit on one.
enum BarRows {
    /// Index ranges, one per row, none wider than `limit` (an item wider than that gets its own row).
    static func split(_ widths: [CGFloat], limit: CGFloat) -> [Range<Int>] {
        var rows: [Range<Int>] = []
        var start = 0
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            if index > start, used + width > limit {
                rows.append(start..<index)
                start = index
                used = 0
            }
            used += width
        }
        if start < widths.count { rows.append(start..<widths.count) }
        return rows
    }

    /// Item reached from `index` by going up or down one row: the one closest in horizontal position.
    static func vertical(from index: Int, by step: Int, widths: [CGFloat], rows: [Range<Int>]) -> Int {
        guard let row = rows.firstIndex(where: { $0.contains(index) }), rows.indices.contains(row + step) else { return index }
        // Rows are right-aligned: measure from the right edge.
        func center(_ i: Int, in range: Range<Int>) -> CGFloat {
            widths[i..<range.upperBound].reduce(0, +) - widths[i] / 2
        }
        let x = center(index, in: rows[row])
        let target = rows[row + step]
        return target.min { abs(center($0, in: target) - x) < abs(center($1, in: target) - x) } ?? index
    }
}
