import AppKit
import Combine

/// Shows a hidden item for a moment when its icon changes. Only for items the user picked: each one
/// is captured every few seconds, which has a small energy cost.
@MainActor
final class ItemWatcher {
    private unowned let services: AppServices
    private var loop: Task<Void, Never>?
    private var subscription: AnyCancellable?
    private var signatures: [ItemIdentity: ImageSignature] = [:]
    private var shownAt: [ItemIdentity: ContinuousClock.Instant] = [:]
    private var wasDark: Bool?

    /// An item that changes all the time (a clock, a network meter) shows at most this often.
    private static let cooldown: Duration = .seconds(60)
    private static let visibleTime: Duration = .seconds(4)

    init(services: AppServices) {
        self.services = services
        subscription = services.prefs.$watchedItems.sink { [weak self] items in self?.update(items) }
    }

    private func update(_ items: Set<ItemIdentity>) {
        signatures = signatures.filter { items.contains($0.key) }
        guard !items.isEmpty else {
            loop?.cancel()
            loop = nil
            return
        }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(ProcessInfo.processInfo.isLowPowerModeEnabled ? 20 : 5))
                guard let self, !Task.isCancelled else { return }
                await self.check()
            }
        }
    }

    private func check() async {
        guard Permission.screenRecording.isGranted, Permission.accessibility.isGranted, CGDisplayIsAsleep(CGMainDisplayID()) == 0,
              !services.mover.isMoving, !services.activator.isBusy else { return }
        let dark = services.menuBarAppearance.isDark
        if dark != wasDark {
            // Every icon is redrawn in the other color: start over.
            wasDark = dark
            signatures.removeAll()
        }
        let cached = services.cachedSnapshot
        guard let snapshot = cached != nil ? cached : await services.activeSnapshot() else { return }

        var changed: [MenuBarItem] = []
        for item in snapshot.items where services.prefs.watchedItems.contains(item.identity) {
            guard let image = ScreenCapture.cgImage(windowID: item.windowID) ?? PrivateCGS.captureWindow(item.windowID),
                  let now = ImageSignature(image) else { continue }
            let before = signatures.updateValue(now, forKey: item.identity)
            if let before, now.differs(from: before), snapshot.section(of: item) != .shown { changed.append(item) }
        }
        changed.removeAll { item in shownAt[item.identity].map { ContinuousClock.now - $0 < Self.cooldown } ?? false }
        guard !changed.isEmpty, services.hider.state == .hidden, !services.barPanel.isVisible, !services.searchPanel.isVisible else { return }
        for item in changed { shownAt[item.identity] = .now }
        Log.menuBar.info("Changed: \(changed.map(\.identity.description).joined(separator: ", "), privacy: .public)")
        await services.showBriefly(changed, in: snapshot, for: Self.visibleTime)
    }
}
