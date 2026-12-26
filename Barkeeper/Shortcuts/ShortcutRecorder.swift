import AppKit
import SwiftUI

/// Button that shows a shortcut and records a new one when clicked.
struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo?
    var isRejected = false
    /// Pauses the registered shortcuts while recording.
    let setRecording: (Bool) -> Void
    @State private var monitor: Any?

    private var isRecording: Bool { monitor != nil }

    var body: some View {
        HStack(spacing: 6) {
            if isRejected && !isRecording {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help(L("Another app already uses this shortcut."))
            }
            Button { isRecording ? stop() : start() } label: {
                Text(isRecording ? L("Type shortcut…") : combo?.display ?? L("Record Shortcut"))
                    .foregroundStyle(isRecording || combo == nil ? .secondary : .primary)
                    .frame(minWidth: 110)
            }
            Button { combo = nil } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .help(L("Clear shortcut"))
                .accessibilityLabel(L("Clear shortcut"))
                .opacity(combo == nil || isRecording ? 0 : 1)
                .disabled(combo == nil || isRecording)
        }
        .onDisappear { stop() }
    }

    private func start() {
        setRecording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            // Clicking elsewhere cancels; the click itself goes through.
            guard event.type == .keyDown else {
                DispatchQueue.main.async { stop() }
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let plain = flags.isDisjoint(with: [.command, .option, .control])
            if event.keyCode == 53, plain { // Escape
                stop()
            } else if event.keyCode == 51, plain { // Delete
                combo = nil
                stop()
            } else if let new = KeyCombo(keyCode: event.keyCode, flags: flags) {
                combo = new
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        setRecording(false)
    }
}
