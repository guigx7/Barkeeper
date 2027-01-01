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
