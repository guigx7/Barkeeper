import AppKit
import XCTest

@MainActor
final class FakePower: PowerHolding {
    var works = true
    private(set) var held: Bool?
    func hold(display: Bool) -> Bool {
        if works { held = display }
        return works
    }
    func release() { held = nil }
}

@MainActor
final class KeepAwakeTests: XCTestCase {
    private var power: FakePower!
    private var awake: KeepAwake!
    private var now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar = Calendar(identifier: .gregorian)

    override func setUp() async throws {
        Preferences.shared.awakeKeepsDisplayOn = true
        calendar.timeZone = TimeZone(identifier: "UTC")!
        power = FakePower()
        awake = KeepAwake(power: power, prefs: .shared, now: { [unowned self] in now })
    }

    override func tearDown() async throws {
        awake.stop()
        Preferences.shared.awakeKeepsDisplayOn = true
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    func testUntilPastTimeMeansTomorrow() {
        let until = AwakeDuration.until(hour: 8, minute: 0)
        XCTAssertEqual(until.end(from: date(10, 22), calendar: calendar), date(11, 8))
        XCTAssertEqual(until.end(from: date(10, 6), calendar: calendar), date(10, 8))
    }

    func testUnlimitedHasNoEnd() {
        XCTAssertNil(AwakeDuration.unlimited.end(from: now, calendar: calendar))
        awake.start(.unlimited)
        XCTAssertTrue(awake.isActive)
        XCTAssertNil(awake.session?.end)
    }

    func testAnotherDurationRestarts() {
        awake.start(.minutes(15))
        now += 600
        awake.toggle(.minutes(60))
        XCTAssertEqual(awake.session?.end, now + 3600)
    }

    func testSameDurationStops() {
        awake.toggle(.minutes(15))
        XCTAssertEqual(power.held, true)
        awake.toggle(.minutes(15))
        XCTAssertFalse(awake.isActive)
        XCTAssertNil(power.held)
    }

    func testWakingAfterTheEndStops() {
        awake.start(.minutes(15))
        awake.checkEnd()
        XCTAssertTrue(awake.isActive)
        now += 3 * 3600
        awake.checkEnd()
        XCTAssertFalse(awake.isActive)
        XCTAssertNil(power.held)
    }

    func testDisplayPreferenceAppliesLive() {
        awake.start(.unlimited)
        Preferences.shared.awakeKeepsDisplayOn = false
        XCTAssertEqual(power.held, false)
        XCTAssertTrue(awake.isActive)
    }

    func testFailedHoldDoesNotStart() {
        power.works = false
        awake.start(.minutes(15))
        XCTAssertFalse(awake.isActive)
        XCTAssertNotNil(awake.message)
    }
}
