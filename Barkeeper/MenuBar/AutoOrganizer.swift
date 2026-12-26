import AppKit

/// Arranges the menu bar without being asked: after a profile switch, and, if enabled, whenever apps
/// or displays change. Moving items takes over the pointer for a moment, so it waits until the user
/// is not in the middle of something.
@MainActor
final class AutoOrganizer {
    private unowned let services: AppServices
    private var waiting: Task<Void, Never>?
    private var isOrganizing = false
    /// Asked for while organizing: run once more afterwards.
    private var again = false
    /// The user asked for this one (profile switch): don't wait for them to be idle.
    private var isUrgent = false
    private var observer: NSObjectProtocol?
    /// When each menu-like window was first seen. One that stays is another app's overlay, not a menu.
    private var menusSeen: [CGWindowID: ContinuousClock.Instant] = [:]

    init(services: AppServices) {
        self.services = services
        observer = NotificationCenter.default.addObserver(forName: .barkeeperMenuBarChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.services.prefs.autoOrganize else { return }
                self.request()
            }
        }
    }

    func request(urgent: Bool = false) {
        isUrgent = isUrgent || urgent
        // Never cancel a running session: half a drag would leave an item anywhere.
        guard !isOrganizing else {
            again = true
            return
        }
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(urgent ? 200 : 1500))
            let deadline = ContinuousClock.now + .seconds(600)
            while let self, !Task.isCancelled, !self.canMoveNow {
                guard ContinuousClock.now < deadline else { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
            guard let self, !Task.isCancelled else { return }
            self.run()
        }
    }

    private func run() {
        isOrganizing = true
        let urgent = isUrgent
        isUrgent = false
        // Its own task, out of reach of `waiting?.cancel()`.
        Task {
            await services.layout.organizeIfNeeded(retryFailed: urgent)
            isOrganizing = false
            if again {
                again = false
                request()
            }
        }
    }

    private func isMenuOpen() -> Bool {
        let open = WindowServer.openMenuWindows()
        menusSeen = menusSeen.filter { open.contains($0.key) }
        for id in open where menusSeen[id] == nil { menusSeen[id] = .now }
        return menusSeen.values.contains { ContinuousClock.now - $0 < .seconds(20) }
    }

    private var canMoveNow: Bool {
        guard Permission.accessibility.isGranted, !services.mover.isMoving, !services.activator.isBusy,
              !services.barPanel.isVisible, !services.searchPanel.isVisible, services.layout.dragging == nil,
              services.layout.editingGroup == nil, NSEvent.pressedMouseButtons == 0, !isMenuOpen() else { return false }
        guard !isUrgent else { return true }
        let anyInput = CGEventType(rawValue: ~0)!
        return services.hider.state == .hidden
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) > 1.5
    }
}
