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
