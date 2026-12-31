import AppKit
import SwiftUI

/// Pieces the monitoring tabs share.
enum MonitorFormat {
    static func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }
    /// In the unit the user chose in System Settings.
    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
    static func memory(_ bytes: UInt64) -> String { Int64(clamping: bytes).formatted(.byteCount(style: .memory)) }
    static func file(_ bytes: UInt64) -> String { Int64(clamping: bytes).formatted(.byteCount(style: .file)) }
    static func watts(_ watts: Double) -> String { "\(watts.formatted(.number.precision(.fractionLength(watts < 10 ? 1 : 0)))) W" }
    static func time(minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2))
    }
}

/// A label with its value on the trailing edge.
struct MonitorRow: View {
    let label: String
    var detail: String?
    var symbol: String?
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(L(label)).font(.system(size: 12))
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, Metrics.inset)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

struct MonitorDivider: View {
    var body: some View { Divider().padding(.horizontal, Metrics.inset).padding(.vertical, 4) }
}

/// A heading that opens the apps behind its value.
struct AppListHeader<Trailing: View>: View {
    let label: String
    let list: AppList
    @ObservedObject var monitor: Monitor
    @ViewBuilder var trailing: Trailing

    var body: some View {
        let open = monitor.list == list
        Button { monitor.toggle(list) } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 10)
                Text(L(label)).font(.system(size: 12))
                trailing
            }
            .padding(.horizontal, Metrics.inset)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Show the apps using the most"))
        .accessibilityHint(L("Show the apps using the most"))
        .accessibilityValue(L(open ? "Expanded" : "Collapsed"))
    }
}

/// The apps under an open heading.
struct AppUseList: View {
    let apps: [AppUse]?
    let format: (Double) -> String

    var body: some View {
        VStack(spacing: 0) {
            if let apps, !apps.isEmpty {
                ForEach(apps) { app in AppRow(id: app.id, name: app.name) { Text(format(app.value)) } }
            } else {
                MonitorNote(text: apps == nil ? "Measuring…" : "No app stands out right now.")
            }
        }
        .padding(.vertical, 2)
    }
}

struct MonitorNote: View {
    let text: String

    var body: some View {
        Text(L(text)).font(.system(size: 11)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.inset).padding(.vertical, 4)
    }
}

struct AppRow<Value: View>: View {
    let id: String
    let name: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if id.hasSuffix(".app") {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: id)).resizable()
                } else {
                    Image(systemName: "terminal").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            Text(name).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            value.font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Metrics.inset)
        .frame(height: 22)
        .accessibilityElement(children: .combine)
    }
}

/// Thin horizontal bar for a share of the whole.
struct Meter: View {
    let share: Double

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1))
                Capsule().fill(Color.chartBlue).frame(width: max(5, area.size.width * min(1, share)))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Takes the height its content wants, up to a limit; the scroll view inside handles the rest.
struct CappedHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
