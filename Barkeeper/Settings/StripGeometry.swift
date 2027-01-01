import CoreGraphics

/// Where things are in a section's strip: items sit against the right edge, and the strip scrolls
/// when they don't fit. Positions are in the scrolled content, not in the part that shows.
enum StripGeometry {
    static func contentWidth(widths: [CGFloat], strip: CGFloat, padding: CGFloat) -> CGFloat {
        max(strip, widths.reduce(0, +) + 2 * padding)
    }

    /// Index where an item dropped at `x` lands.
    static func index(at x: CGFloat, widths: [CGFloat], strip: CGFloat, padding: CGFloat) -> Int {
        var edge = contentWidth(widths: widths, strip: strip, padding: padding) - padding - widths.reduce(0, +)
        for (i, width) in widths.enumerated() {
            if x < edge + width / 2 { return i }
            edge += width
        }
        return widths.count
    }
}
