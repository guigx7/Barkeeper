import AppKit
import ApplicationServices
import CoreGraphics
import Combine

/// System permissions Barkeeper depends on.
enum Permission: String, CaseIterable, Identifiable, Sendable {
    case accessibility
    case screenRecording

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        }
    }

    var purpose: String {
        switch self {
        case .accessibility:
            "Needed to read, click and move menu bar items."
        case .screenRecording:
            "Needed to show images of hidden menu bar items."
        }
    }

    var isRequired: Bool { self == .accessibility }

    var isGranted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        }
    }

    /// Triggers the system prompt (first time) and opens the matching System Settings pane.
    func request() {
        switch self {
        case .accessibility:
            let key = "AXTrustedCheckOptionPrompt" as CFString
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
        }
        openSettings()
    }

    func openSettings() {
        let anchor = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Observable permission state, polled while someone is watching or a required permission is missing.
@MainActor
final class PermissionsModel: ObservableObject {
    @Published private(set) var granted: [Permission: Bool] = [:]
    private var timer: Timer?
    private var watchers = 0
    private let interval: TimeInterval
    private let check: (Permission) -> Bool
    private var changes: AnyCancellable?

    init(interval: TimeInterval = 1, check: @escaping (Permission) -> Bool = { $0.isGranted }) {
        self.interval = interval
        self.check = check
        // Undocumented, but the only sign that Accessibility was taken away. It comes before the answer changes.
        changes = DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.accessibility.api"))
            .delay(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
    }

    var allGranted: Bool { Permission.allCases.allSatisfy { granted[$0] == true } }
    var requiredGranted: Bool { Permission.allCases.filter(\.isRequired).allSatisfy { granted[$0] == true } }

    func refresh() {
        var next: [Permission: Bool] = [:]
        for p in Permission.allCases { next[p] = check(p) }
        if next != granted {
            Log.platform.info("Permissions: \(next.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: " "), privacy: .public)")
            granted = next
        }
        updateTimer()
    }

    func startPolling() {
        watchers += 1
        updateTimer()
    }

    func stopPolling() {
        watchers = max(0, watchers - 1)
        updateTimer()
    }

    private func updateTimer() {
        guard watchers > 0 || !requiredGranted else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.refresh() }
        }
    }
}
