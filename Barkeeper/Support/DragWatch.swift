import AppKit

/// Tells when a drag is over. SwiftUI only reports drops on its own targets, so letting go anywhere
/// else would leave the drag open forever.
@MainActor
final class DragWatch {
    private let isMouseDown: () -> Bool
    /// The drop itself is delivered a little after the button goes up.
    private let grace: Duration
    private var watching: Task<Void, Never>?

    init(isMouseDown: @escaping () -> Bool = { NSEvent.pressedMouseButtons != 0 }, grace: Duration = .milliseconds(500)) {
        self.isMouseDown = isMouseDown
        self.grace = grace
    }

    func start(onEnd: @escaping () -> Void) {
        stop()
        watching = Task { [isMouseDown, grace] in
            repeat { try? await Task.sleep(for: .milliseconds(100)) } while !Task.isCancelled && isMouseDown()
            try? await Task.sleep(for: grace)
            if !Task.isCancelled { onEnd() }
        }
    }

    func stop() {
        watching?.cancel()
        watching = nil
    }
}
