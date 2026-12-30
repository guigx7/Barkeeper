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

@MainActor
final class AwakeTintTests: XCTestCase {
    func testTintedIconKeepsItsSizeAndColor() throws {
        let plain = try XCTUnwrap(ControlItems.iconImage("custom.bee", tint: nil))
        XCTAssertTrue(plain.isTemplate)
        let tinted = try XCTUnwrap(ControlItems.iconImage("custom.bee", tint: AwakeTint.honey.color))
        XCTAssertFalse(tinted.isTemplate)
        XCTAssertEqual(tinted.size, plain.size)
        let bitmap = try XCTUnwrap(tinted.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let opaque = (0..<bitmap.pixelsWide).flatMap { x in (0..<bitmap.pixelsHigh).compactMap { bitmap.colorAt(x: x, y: $0) } }
            .filter { $0.alphaComponent > 0.95 }.compactMap { $0.usingColorSpace(.sRGB) }
        XCTAssertFalse(opaque.isEmpty)
        XCTAssertTrue(opaque.allSatisfy { $0.redComponent > $0.blueComponent + 0.4 })
    }

    func testNoColorLeavesTheIconAlone() {
        XCTAssertNil(AwakeTint.none.color)
        for tint in AwakeTint.allCases where tint != .none { XCTAssertNotNil(tint.color) }
    }
}

final class ClockTimeTests: XCTestCase {
    func testHoursWrapAroundMidnight() {
        XCTAssertEqual(ClockTime(hour: 23, minute: 30).addingHours(1), ClockTime(hour: 0, minute: 30))
        XCTAssertEqual(ClockTime(hour: 0, minute: 30).addingHours(-1), ClockTime(hour: 23, minute: 30))
    }

    func testMinutesGoToTheNextMultipleOfFive() {
        XCTAssertEqual(ClockTime(hour: 19, minute: 29).steppingMinutes(up: true), ClockTime(hour: 19, minute: 30))
        XCTAssertEqual(ClockTime(hour: 19, minute: 29).steppingMinutes(up: false), ClockTime(hour: 19, minute: 25))
        XCTAssertEqual(ClockTime(hour: 19, minute: 30).steppingMinutes(up: false), ClockTime(hour: 19, minute: 25))
        XCTAssertEqual(ClockTime(hour: 23, minute: 55).steppingMinutes(up: true), ClockTime(hour: 0, minute: 0))
        XCTAssertEqual(ClockTime(hour: 0, minute: 0).steppingMinutes(up: false), ClockTime(hour: 23, minute: 55))
    }

    func testSuggestsARoundTimeAboutAnHourAhead() {
        XCTAssertEqual(ClockTime.suggestion(after: ClockTime(hour: 18, minute: 29)), ClockTime(hour: 19, minute: 30))
        XCTAssertEqual(ClockTime.suggestion(after: ClockTime(hour: 18, minute: 31)), ClockTime(hour: 20, minute: 0))
        XCTAssertEqual(ClockTime.suggestion(after: ClockTime(hour: 23, minute: 10)), ClockTime(hour: 0, minute: 30))
    }
}
