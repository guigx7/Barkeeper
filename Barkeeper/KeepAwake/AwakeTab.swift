import SwiftUI

/// Keep Awake in the icon panel.
struct AwakeTab: View {
    @ObservedObject var awake: KeepAwake
    @ObservedObject var lid: LidGuard
    @ObservedObject var prefs: Preferences
    let setLid: (Bool) -> Void
    private let hasBattery = BatteryState.current() != nil
    @State private var choosingTime = false
    @State private var time = Date().addingTimeInterval(3600)

    init(awake: KeepAwake, lid: LidGuard, prefs: Preferences, setLid: @escaping (Bool) -> Void) {
        self.awake = awake
        self.lid = lid
        self.prefs = prefs
        self.setLid = setLid
    }

    var body: some View {
        SettingsCard {
            status
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(AwakeDuration.presets, id: \.self) { duration in
                    chip(label(duration), selected: awake.session?.duration == duration) { awake.toggle(duration) }
                }
            }
            .padding(.horizontal, Metrics.inset)
            HStack(spacing: 6) {
                chip(L("No limit"), selected: awake.session?.duration == .unlimited) { awake.toggle(.unlimited) }
                chip(L("Until…"), selected: isUntil) { choosingTime.toggle() }
            }
            .padding(.horizontal, Metrics.inset)
            .padding(.top, 6)
            .padding(.bottom, 10)
            if choosingTime {
                HStack {
                    DatePicker(L("Until"), selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.stepperField)
                    Spacer()
                    Button(L("Start")) {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                        awake.start(.until(hour: parts.hour ?? 0, minute: parts.minute ?? 0))
                        choosingTime = false
                    }
                }
                .font(.system(size: 12))
                .padding(.horizontal, Metrics.inset)
                .padding(.bottom, 10)
            }
            if let message = awake.message ?? lid.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.horizontal, Metrics.inset).padding(.bottom, 8)
            }
            Divider().padding(.horizontal, Metrics.inset)
            SettingsRow(label: "Keep the screen on", showsDivider: false) {
                Toggle(L("Keep the screen on"), isOn: $prefs.awakeKeepsDisplayOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            if hasBattery {
                SettingsRow(label: "Work with the lid closed", showsDivider: false) {
                    Toggle(L("Work with the lid closed"), isOn: Binding(get: { prefs.awakeWithLidClosed }, set: { setLid($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
            }
        }
    }

    private var status: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L(awake.isActive ? "Your Mac is staying awake" : "Your Mac can sleep")).font(.system(size: 13, weight: .semibold))
                // Only counts while the panel is open.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(detail(at: context.date)).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Toggle(L("Keep Awake"), isOn: Binding(get: { awake.isActive }, set: { $0 ? awake.start(.unlimited) : awake.stop() }))
                .labelsHidden().toggleStyle(.switch)
        }
        .padding(.horizontal, Metrics.inset)
        .padding(.vertical, 10)
    }

    private var isUntil: Bool {
        if case .until = awake.session?.duration { return true }
        return false
    }

    private func detail(at date: Date) -> String {
        guard awake.isActive else { return L("Pick a time to keep it awake.") }
        guard let end = awake.session?.end else { return L("Until you turn it off") }
        let left = Duration.seconds(max(0, end.timeIntervalSince(date).rounded(.up)))
        return L("%@ left, until %@", left.formatted(.time(pattern: .hourMinuteSecond)), end.formatted(date: .omitted, time: .shortened))
    }

    private func label(_ duration: AwakeDuration) -> String {
        guard case .minutes(let minutes) = duration else { return "" }
        return minutes < 60 ? L("%lld min", minutes) : L("%lld h", minutes / 60)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(selected ? Color.accentColor.opacity(0.22) : Color.tileBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
