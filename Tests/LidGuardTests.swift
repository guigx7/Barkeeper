import XCTest

/// Stands in for sudo and pmset.
final class FakeLid: LidPowering, @unchecked Sendable {
    private let lock = NSLock()
    private var _authorized = false, _disabled = false, _calls: [String] = []
    var cancels = false, failsToRestore = false
    /// Holds the password prompt open until signaled.
    var prompt: DispatchSemaphore?
    let promptShown = DispatchSemaphore(value: 0)
    struct Failure: Error {}

    init(authorized: Bool, disabled: Bool = false) {
        _authorized = authorized
        _disabled = disabled
    }
    var calls: [String] { lock.withLock { _calls } }
    var isAuthorized: Bool { lock.withLock { _authorized } }
    func isSleepDisabled() -> Bool { lock.withLock { _disabled } }
    func authorize() throws {
        promptShown.signal()
        prompt?.wait()
        if cancels { throw LidError.cancelled }
        lock.withLock { _authorized = true; _calls.append("authorize") }
    }
    func revoke() throws { lock.withLock { _authorized = false; _calls.append("revoke") } }
    /// Holds `disablesleep 1` open until signaled.
    var slowStart: DispatchSemaphore?
    let starting = DispatchSemaphore(value: 0)
    func setSleepDisabled(_ on: Bool) throws {
        if on, let slowStart {
            starting.signal()
            slowStart.wait()
        }
        if !on, failsToRestore { throw Failure() }
        lock.withLock { _disabled = on; _calls.append(on ? "1" : "0") }
    }
}

@MainActor
final class LidGuardTests: XCTestCase {
    private var defaults: UserDefaults!
    private var marked: Bool { defaults.bool(forKey: LidGuard.ownedKey) }

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "BarkeeperTests.lid")
        Preferences.shared.awakeWithLidClosed = false
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: "BarkeeperTests.lid")
        Preferences.shared.awakeWithLidClosed = false
    }

    private func make(_ lid: FakeLid, enabled: Bool = true) -> LidGuard {
        Preferences.shared.awakeWithLidClosed = enabled
        return LidGuard(power: lid, prefs: .shared, defaults: defaults)
    }

    func testRuleAllowsOnlyTheTwoCommands() {
        XCTAssertEqual(LidPower.rule(uid: 501),
                       "#501 ALL=(root) NOPASSWD: /usr/bin/pmset disablesleep 1, /usr/bin/pmset disablesleep 0\n")
    }

    func testReadsTheSystemSetting() {
        XCTAssertTrue(LidPower.parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t1\nCurrently in use:\n standby 0"))
        XCTAssertFalse(LidPower.parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t0\nCurrently in use:\n standby 1"))
        XCTAssertFalse(LidPower.parseSleepDisabled("Currently in use:\n standby 1"))
    }

    func testSessionDisablesSleepThenRestoresIt() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        await guardian.sessionChanged(active: true)
        XCTAssertTrue(lid.isSleepDisabled())
        XCTAssertTrue(marked)
        await guardian.sessionChanged(active: false)
        XCTAssertFalse(lid.isSleepDisabled())
        XCTAssertFalse(marked)
    }

    func testLeavesAnotherAppsSettingAlone() async {
        let lid = FakeLid(authorized: true, disabled: true), guardian = make(lid)
        await guardian.sessionChanged(active: true)
        await guardian.sessionChanged(active: false)
        XCTAssertEqual(lid.calls, [])
    }

    func testCancelledPasswordLeavesTheOptionOff() async {
        let lid = FakeLid(authorized: false), guardian = make(lid, enabled: false)
        lid.cancels = true
        await guardian.sessionChanged(active: true)
        await guardian.setEnabled(true)
        XCTAssertFalse(Preferences.shared.awakeWithLidClosed)
        XCTAssertEqual(lid.calls, [])
    }

    func testSessionEndingDuringPasswordDoesNothing() async {
        let lid = FakeLid(authorized: false), guardian = make(lid, enabled: false)
        let prompt = DispatchSemaphore(value: 0)
        lid.prompt = prompt
        await guardian.sessionChanged(active: true)
        let enabling = Task { await guardian.setEnabled(true) }
        await Task.detached { lid.waitForPrompt() }.value
        let ending = Task { await guardian.sessionChanged(active: false) }
        await Task.yield()
        prompt.signal()
        await enabling.value
        await ending.value
        XCTAssertEqual(lid.calls, ["authorize"])
        XCTAssertFalse(marked)
    }

    func testFailedRestoreKeepsTheMark() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        await guardian.sessionChanged(active: true)
        lid.failsToRestore = true
        await guardian.sessionChanged(active: false)
        XCTAssertTrue(marked)
        XCTAssertNotNil(guardian.message)
    }

    func testRecoversAfterACrash() async {
        let lid = FakeLid(authorized: true, disabled: true)
        defaults.set(true, forKey: LidGuard.ownedKey)
        await make(lid).recover()
        XCTAssertFalse(lid.isSleepDisabled())
        XCTAssertFalse(marked)
    }

    func testQuittingRestoresRightAway() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        await guardian.sessionChanged(active: true)
        guardian.restoreNow()
        XCTAssertFalse(lid.isSleepDisabled())
        XCTAssertFalse(marked)
    }

    func testQuittingWhileSleepIsBeingDisabledStillRestoresIt() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        let gate = DispatchSemaphore(value: 0)
        lid.slowStart = gate
        let starting = Task { await guardian.sessionChanged(active: true) }
        await Task.detached { lid.waitForStart() }.value
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { gate.signal() }
        guardian.restoreNow()
        await starting.value
        XCTAssertFalse(lid.isSleepDisabled())
    }

    func testNothingDisablesSleepAfterQuitting() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        guardian.restoreNow()
        await guardian.sessionChanged(active: true)
        XCTAssertEqual(lid.calls, [])
    }

    func testARestoreThatWorksClearsTheWarning() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        await guardian.sessionChanged(active: true)
        lid.failsToRestore = true
        await guardian.sessionChanged(active: false)
        lid.failsToRestore = false
        await guardian.sessionChanged(active: false)
        XCTAssertNil(guardian.message)
        XCTAssertFalse(marked)
    }

    func testRevokeRestoresFirst() async {
        let lid = FakeLid(authorized: true), guardian = make(lid)
        await guardian.sessionChanged(active: true)
        await guardian.revoke()
        XCTAssertEqual(lid.calls, ["1", "0", "revoke"])
        XCTAssertFalse(Preferences.shared.awakeWithLidClosed)
    }

    func testImportedWithoutAuthorizationTurnsOff() async {
        await make(FakeLid(authorized: false)).recover()
        XCTAssertFalse(Preferences.shared.awakeWithLidClosed)
    }

    func testLowBatteryEndsOnlyWithLid() {
        func active(_ percent: Int, onBattery: Bool, lid: Bool) -> Bool {
            Preferences.shared.awakeWithLidClosed = lid
            let awake = KeepAwake(power: FakePower(), prefs: .shared)
            defer { awake.stop() }
            awake.start(.unlimited)
            awake.batteryChanged(BatteryState(percent: percent, onBattery: onBattery))
            return awake.isActive
        }
        XCTAssertFalse(active(19, onBattery: true, lid: true))
        XCTAssertTrue(active(20, onBattery: true, lid: true))
        XCTAssertTrue(active(19, onBattery: false, lid: true))
        XCTAssertTrue(active(19, onBattery: true, lid: false))
    }
}

private extension FakeLid {
    func waitForPrompt() { promptShown.wait() }
    func waitForStart() { starting.wait() }
}
