import Foundation
import IOKit.ps

struct BatteryState: Equatable, Sendable {
    let percent: Int
    let onBattery: Bool

    /// Nil on Macs without a battery.
    static func current() -> BatteryState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = values[kIOPSCurrentCapacityKey] as? Int, let max = values[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return BatteryState(percent: now * 100 / max, onBattery: values[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue)
        }
        return nil
    }
}

/// Reports every battery change for as long as the app runs.
@MainActor
final class BatteryWatcher {
    private let onChange: (BatteryState) -> Void

    init(onChange: @escaping (BatteryState) -> Void) {
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let watcher = Unmanaged<BatteryWatcher>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.report() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        report()
    }

    private func report() {
        if let state = BatteryState.current() { onChange(state) }
    }
}
