import AppKit

/// Runs an action when the process is asked to quit by a signal (`pkill`, `killall`, the install script),
/// which would otherwise end it without `applicationWillTerminate`.
@MainActor
final class TerminationSignal {
    private let source: any DispatchSourceSignal

    init(_ number: Int32 = SIGTERM, perform: @escaping @MainActor () -> Void) {
        // An empty handler, not SIG_IGN: the tools Barkeeper starts would inherit that and never stop.
        // Sendable, because any thread may run it.
        Darwin.signal(number) { @Sendable _ in }
        source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { perform() } }
        source.activate()
    }
}

extension NSApplication {
    /// AppKit ignores `terminate` while a sheet or an alert is open, unless its window says otherwise.
    func allowQuittingOverSheets() {
        for window in windows { window.preventsApplicationTerminationWhenModal = false }
    }
}
