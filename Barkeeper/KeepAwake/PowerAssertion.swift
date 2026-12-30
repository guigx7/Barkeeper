import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac from going to sleep on its own.
@MainActor
protocol PowerHolding: AnyObject {
    /// `display` also keeps the screen on. Calling it again replaces what was held.
    func hold(display: Bool) -> Bool
    func release()
}

@MainActor
final class PowerAssertion: PowerHolding {
    private var id: IOPMAssertionID?

    func hold(display: Bool) -> Bool {
        let type = display ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        var new = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Barkeeper: Keep Awake" as CFString, &new)
        guard result == kIOReturnSuccess else { return false }
        // The new one is in place before the old one goes.
        release()
        id = new
        return true
    }

    func release() {
        if let id { IOPMAssertionRelease(id) }
        id = nil
    }
}
