import SwiftUI

extension Color {
    /// Chart colors, checked for contrast and color blindness on light and dark backgrounds.
    static let chartBlue = chart(light: 0x257DE0, dark: 0x338CED)
    static let chartOrange = chart(light: 0xF47230, dark: 0xE76624)

    private static func chart(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

/// A small chart of the last couple of minutes. The newest reading is on the right edge, so it grows
/// from there after the panel opens. Pointing at it tells the value at that moment.
struct Sparkline: View {
    struct Line {
        let values: [Double]
        var color: Color = .chartBlue
    }

    let lines: [Line]
    /// Value at the dashed line on top.
    let top: Double
    let interval: Duration
    let format: (Double) -> String
    @State private var pointer: CGFloat?
    private static let height: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(format(top))
                Spacer()
                if let reading { Text(reading) }
            }
            .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
            GeometryReader { area in
                let size = area.size
                ZStack {
                    Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: size.width, y: 0)) }
                        .stroke(.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    Path { $0.move(to: CGPoint(x: 0, y: size.height)); $0.addLine(to: CGPoint(x: size.width, y: size.height)) }
                        .stroke(.primary.opacity(0.15), lineWidth: 1)
                    ForEach(lines.indices, id: \.self) { index in
                        let points = points(lines[index].values, in: size)
                        if lines.count == 1, let first = points.first, let last = points.last {
                            Path { path in
                                path.addLines(points)
                                path.addLine(to: CGPoint(x: last.x, y: size.height))
                                path.addLine(to: CGPoint(x: first.x, y: size.height))
                            }
                            .fill(lines[index].color.opacity(0.12))
                        }
                        Path { $0.addLines(points) }
                            .stroke(lines[index].color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                    if let age {
                        let x = size.width - CGFloat(age) * step(size.width)
                        Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }
                            .stroke(.primary.opacity(0.35), lineWidth: 1)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let point) = phase { pointer = (size.width - point.x) / step(size.width) } else { pointer = nil }
                }
            }
            .frame(height: Self.height)
        }
        // The number next to the chart already says the current value.
        .accessibilityHidden(true)
    }

    /// How many readings ago the pointer is.
    private var age: Int? {
        let count = lines.map(\.values.count).max() ?? 0
        guard let pointer, count > 0 else { return nil }
        let age = Int(pointer.rounded())
        return (0..<count).contains(age) ? age : nil
    }

    private var reading: String? {
        guard let age else { return nil }
        let values = lines.compactMap { $0.values.count > age ? format($0.values[$0.values.count - 1 - age]) : nil }
        return values.joined(separator: " · ") + " · " + L("%lld s ago", Int((interval * age) / .seconds(1)))
    }

    private func step(_ width: CGFloat) -> CGFloat { width / CGFloat(History.length - 1) }

    private func points(_ values: [Double], in size: CGSize) -> [CGPoint] {
        values.enumerated().map { index, value in
            CGPoint(x: size.width - CGFloat(values.count - 1 - index) * step(size.width),
                    y: size.height * (1 - min(1, max(0, value / top))))
        }
    }
}
