import Combine
import Foundation

/// Changes the setting one call at a time, and never disables sleep once Barkeeper is quitting.
private final class SleepSwitch: @unchecked Sendable {
    private let power: LidPowering
    private let lock = NSLock()
    private var quitting = false

    init(_ power: LidPowering) { self.power = power }

    /// False when refused because Barkeeper is quitting.
    func disable() throws -> Bool {
        try lock.withLock {
            if quitting { return false }
            try power.setSleepDisabled(true)
            return true
        }
    }

    func restore() throws { try lock.withLock { try power.setSleepDisabled(false) } }

    /// Waits for a change in progress, so nothing lands after the restore.
    func quit(restoring: Bool) throws {
        try lock.withLock {
            quitting = true
            if restoring { try power.setSleepDisabled(false) }
        }
    }
}

/// Decides when sleep is disabled for a closed lid, and makes sure it comes back.
@MainActor
final class LidGuard: ObservableObject {
    /// Set while Barkeeper is the one that disabled sleep, so a crash can be undone on the next launch.
    /// Not a preference: it never goes into a backup.
    nonisolated static let ownedKey = "awakeLidOwned"

    @Published private(set) var isAuthorized: Bool
    @Published var message: String?

    private let power: LidPowering
    private let sleep: SleepSwitch
    private let prefs: Preferences
    private let defaults: UserDefaults
    private var sessionActive = false
    private var last: Task<Void, Never>?

    private var owned: Bool {
        get { defaults.bool(forKey: Self.ownedKey) }
        set { defaults.set(newValue, forKey: Self.ownedKey) }
    }

    init(power: LidPowering, prefs: Preferences, defaults: UserDefaults = .standard) {
        self.power = power
        sleep = SleepSwitch(power)
        self.prefs = prefs
        self.defaults = defaults
        isAuthorized = power.isAuthorized
    }

    /// Asks for the administrator password the first time.
    func setEnabled(_ on: Bool) async {
        await serially { [self] in
            message = nil
            if on, !power.isAuthorized {
                do {
                    try await offMain { try $0.authorize() }
                } catch {
                    if case LidError.cancelled = error {} else { message = L("The permission couldn't be installed. Try again.") }
                    prefs.awakeWithLidClosed = false
                    return
                }
            }
            isAuthorized = power.isAuthorized
            prefs.awakeWithLidClosed = on
            await update()
        }
    }

    func sessionChanged(active: Bool) async {
        sessionActive = active
        await serially { [self] in await update() }
    }

    /// At launch: undoes what a crash left behind.
    func recover() async {
        await serially { [self] in
            if prefs.awakeWithLidClosed, !power.isAuthorized { prefs.awakeWithLidClosed = false }
            await update()
        }
    }

    /// When quitting, there is no time to wait for anything else.
    func restoreNow() {
        sessionActive = false
        let restoring = owned
        guard (try? sleep.quit(restoring: restoring)) != nil, restoring else { return }
        owned = false
    }

    func revoke() async {
        await serially { [self] in
            message = nil
            prefs.awakeWithLidClosed = false
            await update()
            // Without the rule there would be no way to restore sleep.
            guard !owned else { return }
            do {
                try await offMain { try $0.revoke() }
            } catch {
                if case LidError.cancelled = error {} else { message = L("The permission couldn't be removed. Try again.") }
            }
            isAuthorized = power.isAuthorized
        }
    }

    /// Brings the system in line with the session and the preference as they are now.
    private func update() async {
        let wanted = sessionActive && prefs.awakeWithLidClosed && power.isAuthorized
        if wanted, !owned {
            // Already disabled by someone else: theirs to restore.
            let power = power
            if await Task.detached(operation: { power.isSleepDisabled() }).value { return }
            owned = true
            do {
                let sleep = sleep
                if try await !Task.detached(operation: { try sleep.disable() }).value { owned = false }
            } catch {
                owned = false
                message = L("Your Mac will still sleep when you close the lid. Remove the permission in Settings and turn this on again.")
            }
        } else if !wanted, owned {
            do {
                let sleep = sleep
                try await Task.detached { try sleep.restore() }.value
                owned = false
                message = nil
            } catch {
                message = L("Normal sleep couldn't be restored. Barkeeper tries again the next time it opens.")
            }
        }
    }

    private func offMain(_ work: @escaping @Sendable (LidPowering) throws -> Void) async throws {
        let power = power
        try await Task.detached { try work(power) }.value
    }

    /// One change at a time, in order.
    private func serially(_ work: @escaping @MainActor () async -> Void) async {
        let previous = last
        let task = Task {
            await previous?.value
            await work()
        }
        last = task
        await task.value
    }
}
