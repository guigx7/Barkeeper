import AppKit
import Combine

/// How long to keep the Mac awake.
enum AwakeDuration: Hashable, Sendable {
    case minutes(Int)
    case unlimited
    case until(hour: Int, minute: Int)

    static let presets: [AwakeDuration] = [15, 30, 60, 120, 240, 480].map { .minutes($0) }

    /// Nil when it never ends. A time that already passed today means tomorrow.
    func end(from date: Date, calendar: Calendar) -> Date? {
        switch self {
        case .minutes(let minutes): date.addingTimeInterval(Double(minutes) * 60)
        case .unlimited: nil
        case .until(let hour, let minute):
            calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime)
        }
    }
}

/// The one Keep Awake session. Everything else only watches it.
@MainActor
final class KeepAwake: ObservableObject {
    struct Session: Equatable {
        let duration: AwakeDuration
        let end: Date?
    }

    @Published private(set) var session: Session?
    @Published var message: String?

    private let power: PowerHolding
    private let prefs: Preferences
    private let now: () -> Date
    private var timer: Timer?
    private var battery: BatteryState?
    /// With the lid closed nobody sees the battery run out.
    private static let lowestBattery = 20
    private var subscriptions: Set<AnyCancellable> = []

    var isActive: Bool { session != nil }

    init(power: PowerHolding, prefs: Preferences, now: @escaping () -> Date = { Date() }) {
        self.power = power
        self.prefs = prefs
        self.now = now
        prefs.$awakeKeepsDisplayOn.dropFirst().removeDuplicates().sink { [weak self] display in
            guard let self, self.isActive else { return }
            if !self.power.hold(display: display) { self.message = L("macOS didn't allow this change. Try again.") }
        }.store(in: &subscriptions)
        prefs.$awakeWithLidClosed.dropFirst().sink { [weak self] lid in self?.checkBattery(lid: lid) }.store(in: &subscriptions)
        // Timers stand still while the Mac sleeps.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.checkEnd() }
        }.store(in: &subscriptions)
    }

    func start(_ duration: AwakeDuration) {
        message = nil
        guard power.hold(display: prefs.awakeKeepsDisplayOn) else {
            message = L("macOS didn't allow Barkeeper to keep the Mac awake. Try again.")
            return
        }
        session = Session(duration: duration, end: duration.end(from: now(), calendar: .current))
        schedule()
        checkBattery(lid: prefs.awakeWithLidClosed)
    }

    func batteryChanged(_ state: BatteryState) {
        battery = state
        checkBattery(lid: prefs.awakeWithLidClosed)
    }

    private func checkBattery(lid: Bool) {
        guard isActive, lid, let battery, battery.onBattery, battery.percent < Self.lowestBattery else { return }
        stop()
        message = L("Stopped: the battery is below 20%.")
    }

    /// Starts this duration, or stops when it is the one running.
    func toggle(_ duration: AwakeDuration) {
        if session?.duration == duration { stop() } else { start(duration) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        guard isActive else { return }
        power.release()
        session = nil
    }

    func checkEnd() {
        guard let end = session?.end else { return }
        if now() >= end { stop() } else { schedule() }
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard let end = session?.end else { return }
        let timer = Timer(timeInterval: max(0.1, end.timeIntervalSince(now())), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkEnd() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
