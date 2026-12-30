import SwiftUI

/// Picks the time a Keep Awake session ends.
struct UntilPicker: View {
    @State private var time = ClockTime.suggestion(after: .now())
    let start: (AwakeDuration) -> Void

    private var duration: AwakeDuration { .until(hour: time.hour, minute: time.minute) }
    private var usesAMPM: Bool { [.oneToTwelve, .zeroToEleven].contains(Locale.current.hourCycle) }

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                column(hourText, name: "Hour", value: hourText, up: { time = time.addingHours(1) }, down: { time = time.addingHours(-1) })
                Text(verbatim: ":").font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                column(String(format: "%02d", time.minute), name: "Minutes", value: "\(time.minute)",
                       up: { time = time.steppingMinutes(up: true) }, down: { time = time.steppingMinutes(up: false) })
            }
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.everyMinute) { context in summary(at: context.date) }
                Button { start(duration) } label: {
                    Text(L("Start"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(Color.tileBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var hourText: String {
        usesAMPM ? "\((time.hour + 11) % 12 + 1)" : String(format: "%02d", time.hour)
    }

    @ViewBuilder
    private func summary(at now: Date) -> some View {
        if let end = duration.end(from: now, calendar: .current) {
            VStack(alignment: .leading, spacing: 1) {
                Text(L(Calendar.current.isDate(end, inSameDayAs: now) ? "Today" : "Tomorrow")
                     + (usesAMPM ? ", " + end.formatted(date: .omitted, time: .shortened) : ""))
                    .font(.system(size: 12, weight: .medium))
                Text(L("In %@", Duration.seconds((end.timeIntervalSince(now) / 60).rounded(.up) * 60)
                    .formatted(.units(allowed: [.hours, .minutes], width: .narrow))))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func column(_ text: String, name: String, value: String, up: @escaping () -> Void, down: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            arrow("chevron.up", up)
            Text(text).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit().frame(width: 40)
            arrow("chevron.down", down)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L(name))
        .accessibilityValue(value)
        .accessibilityAdjustableAction { $0 == .increment ? up() : down() }
    }

    /// Holding it down keeps going.
    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 40, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }
}
