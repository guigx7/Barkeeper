import Foundation

/// Runs an action when the process is asked to quit by a signal (`pkill`, `killall`, the install script),
/// which would otherwise end it without `applicationWillTerminate`.
@MainActor
final class TerminationSignal {
    private let source: any DispatchSourceSignal

    init(_ number: Int32 = SIGTERM, perform: @escaping @MainActor () -> Void) {
        // An empty handler, not SIG_IGN: the tools Barkeeper starts would inherit that and never stop.
        Darwin.signal(number) { _ in }
        source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { perform() } }
        source.activate()
    }
}
