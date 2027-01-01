import AppKit
import XCTest

@MainActor
final class UncancelledTests: XCTestCase {
    func testWaitsEvenWhenTheCallerWasCancelled() async {
        let task = Task { @MainActor () -> Duration in
            while !Task.isCancelled { await Task.yield() }
            return await uncancelled {
                let start = ContinuousClock.now
                try? await Task.sleep(for: .milliseconds(60))
                return ContinuousClock.now - start
            }
        }
        task.cancel()
        let waited = await task.value
        XCTAssertGreaterThanOrEqual(waited, .milliseconds(60))
    }
}

@MainActor
final class DragTests: XCTestCase {
    private let id = ItemIdentity(namespace: "app", name: "a")

    func testLettingGoOutsideEndsTheDrag() async throws {
        var down = true
        let model = LayoutModel(services: nil, dragWatch: DragWatch(isMouseDown: { down }, grace: .milliseconds(50)))
        model.beginDrag(id)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.dragging, id)
        down = false
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(model.dragging)
    }

    func testAnOldDragDoesNotEndTheNextOne() async throws {
        var down = false
        let model = LayoutModel(services: nil, dragWatch: DragWatch(isMouseDown: { down }, grace: .milliseconds(200)))
        model.beginDrag(id)
        model.endDrag()
        down = true
        let next = ItemIdentity(namespace: "app", name: "b")
        model.beginDrag(next)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(model.dragging, next)
        model.endDrag()
    }
}

final class StripGeometryTests: XCTestCase {
    func testFewItemsSitOnTheRight() {
        let widths: [CGFloat] = [30, 30]
        XCTAssertEqual(StripGeometry.contentWidth(widths: widths, strip: 430, padding: 10), 430)
        // Items at 360...390 and 390...420.
        XCTAssertEqual(StripGeometry.index(at: 5, widths: widths, strip: 430, padding: 10), 0)
        XCTAssertEqual(StripGeometry.index(at: 380, widths: widths, strip: 430, padding: 10), 1)
        XCTAssertEqual(StripGeometry.index(at: 425, widths: widths, strip: 430, padding: 10), 2)
    }

    func testManyItemsStartAtTheLeftEdgeOfTheContent() {
        let widths = [CGFloat](repeating: 34, count: 30)
        XCTAssertEqual(StripGeometry.contentWidth(widths: widths, strip: 430, padding: 10), 1040)
        XCTAssertEqual(StripGeometry.index(at: 12, widths: widths, strip: 430, padding: 10), 0)
        XCTAssertEqual(StripGeometry.index(at: 10 + 34 * 15, widths: widths, strip: 430, padding: 10), 15)
        XCTAssertEqual(StripGeometry.index(at: 1038, widths: widths, strip: 430, padding: 10), 30)
    }

    func testAnEmptyStripTakesTheFirstPlace() {
        XCTAssertEqual(StripGeometry.index(at: 200, widths: [], strip: 430, padding: 10), 0)
    }
}

final class TriggerTests: XCTestCase {
    private func window(_ owner: String, layer: Int, _ frame: CGRect) -> WindowInfo {
        WindowInfo([kCGWindowNumber as String: CGWindowID(1), kCGWindowOwnerPID as String: pid_t(1),
                    kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer,
                    kCGWindowBounds as String: frame.dictionaryRepresentation as NSDictionary])!
    }

    func testOnlyAVisibleMenuBarCounts() {
        let bar = window("Window Server", layer: WindowServer.menuBarLayer, CGRect(x: 0, y: 0, width: 1470, height: 33))
        let app = window("Safari", layer: 0, CGRect(x: 0, y: 0, width: 1470, height: 956))
        let point = CGPoint(x: 700, y: 10)
        XCTAssertTrue(WindowServer.isMenuBarVisible(at: point, in: [app, bar]))
        XCTAssertFalse(WindowServer.isMenuBarVisible(at: point, in: [app]))
        // Another display's bar doesn't count for this one.
        XCTAssertFalse(WindowServer.isMenuBarVisible(at: CGPoint(x: 1600, y: 10), in: [app, bar]))
    }

    @MainActor
    func testListensToTheMouseMovingOnlyForHover() {
        let moved: CGEventMask = 1 << CGEventType.mouseMoved.rawValue
        XCTAssertEqual(BarTriggers.eventMask(hover: false) & moved, 0)
        XCTAssertNotEqual(BarTriggers.eventMask(hover: true) & moved, 0)
        XCTAssertNotEqual(BarTriggers.eventMask(hover: false) & (1 << CGEventType.scrollWheel.rawValue), 0)
    }
}

@MainActor
final class PermissionsTests: XCTestCase {
    func testKeepsLookingUntilTheRequiredPermissionIsGranted() async throws {
        var granted = false
        let model = PermissionsModel(interval: 0.02) { $0 == .accessibility && granted }
        XCTAssertFalse(model.requiredGranted)
        granted = true
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(model.requiredGranted)
    }

    func testOneWatcherLeavingDoesNotStopTheOther() async throws {
        var screen = false
        let model = PermissionsModel(interval: 0.02) { $0 == .accessibility || screen }
        model.startPolling()
        model.startPolling()
        model.stopPolling()
        screen = true
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(model.allGranted)
        model.stopPolling()
    }
}

@MainActor
final class TerminationSignalTests: XCTestCase {
    func testRunsTheActionInsteadOfDying() async {
        let received = expectation(description: "signal")
        let signal = TerminationSignal(SIGUSR1) { received.fulfill() }
        kill(getpid(), SIGUSR1)
        await fulfillment(of: [received], timeout: 2)
        withExtendedLifetime(signal) {}
    }

    /// The system may hand the signal to any thread.
    func testSurvivesTheSignalOnAnotherThread() async {
        let survived = expectation(description: "handled")
        let signal = TerminationSignal(SIGUSR2) {}
        Thread.detachNewThread {
            pthread_kill(pthread_self(), SIGUSR2)
            survived.fulfill()
        }
        await fulfillment(of: [survived], timeout: 2)
        withExtendedLifetime(signal) {}
    }

    /// AppKit refuses to quit while a sheet, like the group editor, is open.
    func testAnOpenSheetDoesNotKeepTheAppOpen() {
        let sheet = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: .titled, backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        XCTAssertTrue(sheet.preventsApplicationTerminationWhenModal)
        NSApplication.shared.allowQuittingOverSheets()
        XCTAssertFalse(sheet.preventsApplicationTerminationWhenModal)
    }

    /// Child processes inherit ignored signals, but not handlers.
    func testToolsStillStop() async throws {
        let signal = TerminationSignal {}
        let start = ContinuousClock.now
        let task = Task { await CommandLineTool.run("/bin/sleep", ["8"], timeout: 20) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        _ = await task.value
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(3))
        withExtendedLifetime(signal) {}
    }
}

@MainActor
final class ArrangedProfileTests: XCTestCase {
    /// Until the bar is arranged for the new profile, what it shows, and any drop, belongs to the old one.
    func testTheBarBelongsToTheOldProfileUntilItIsArranged() throws {
        let suite = "BarkeeperTests.profiles"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ProfileStore(defaults: defaults)
        let first = store.book.activeID
        store.add(name: "Desk")
        XCTAssertEqual(store.arrangedID, first)
        store.barArranged(for: store.book.activeID)
        XCTAssertEqual(store.arrangedID, store.book.activeID)
        // A removed profile can't own the bar.
        store.remove(store.book.activeID)
        XCTAssertEqual(store.arrangedID, first)
    }
}

/// macOS 27 draws the whole bar in one window: status items have none of their own.
@MainActor
final class SingleWindowMenuBarTests: XCTestCase {
    func testADividerTakesTheRoomUpToTheNotch() {
        // Wider than the bar and macOS leaves it out, which shows everything it should hide.
        XCTAssertEqual(ControlItems.collapsedLength(iconMinX: 1102, notchMaxX: 824.5), 261.5)
        // An icon against the notch still needs a divider that exists.
        XCTAssertEqual(ControlItems.collapsedLength(iconMinX: 830, notchMaxX: 824.5), 1)
    }

    func testOnlyAnErrorForNothingThereIsEmptySpace() {
        XCTAssertFalse(AX.isItem(hitTest: .notImplemented))
        XCTAssertFalse(AX.isItem(hitTest: .noValue))
        XCTAssertTrue(AX.isItem(hitTest: .success))
        // No answer in time: better to do nothing than to act on top of an icon.
        XCTAssertTrue(AX.isItem(hitTest: .cannotComplete))
    }

    func testKnowsBarkeepersOwnItemsWithoutAsking() {
        let icon = CGRect(x: 1102, y: 4, width: 36, height: 24), divider = CGRect(x: 824, y: 4, width: 278, height: 24)
        XCTAssertEqual(BarTriggers.ownItem(at: CGPoint(x: 1120, y: 1), frames: [divider, icon]), .item)
        // The room a closed divider takes looks empty.
        XCTAssertEqual(BarTriggers.ownItem(at: CGPoint(x: 900, y: 10), frames: [divider, icon]), .divider)
        XCTAssertNil(BarTriggers.ownItem(at: CGPoint(x: 1200, y: 10), frames: [divider, icon]))
    }
}
