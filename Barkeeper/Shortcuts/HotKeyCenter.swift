import AppKit
import Carbon.HIToolbox

/// Registers global shortcuts with the system (Carbon hot keys: no extra permission, and the
/// keystroke never reaches the app in front).
@MainActor
final class HotKeyCenter: ObservableObject {
    /// Shortcuts the system refused, usually because another app already uses them.
    @Published private(set) var rejected: Set<ShortcutAction> = []
    var perform: ((ShortcutAction) -> Void)?

    private var registered: [UInt32: (ref: EventHotKeyRef, action: ShortcutAction)] = [:]
    private var current: [ShortcutAction: KeyCombo] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x424B5052 // "BKPR"

    /// Replaces every registered shortcut.
    func set(_ shortcuts: [ShortcutAction: KeyCombo]) {
        current = shortcuts
        register()
    }

    /// While a shortcut is being recorded none may fire, or its keys could not be typed.
    var isPaused = false {
        didSet { if isPaused != oldValue { register() } }
    }

    private func register() {
        for entry in registered.values { UnregisterEventHotKey(entry.ref) }
        registered.removeAll()
        guard !isPaused else { return }
        installHandlerIfNeeded()
        var refused: Set<ShortcutAction> = []
        for (action, combo) in current {
            var ref: EventHotKeyRef?
            let id = nextID
            nextID += 1
            let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered[id] = (ref, action)
            } else {
                refused.insert(action)
                Log.app.notice("Shortcut for \(action.id, privacy: .public) refused: \(status)")
            }
        }
        rejected = refused
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            let pressed = id.id
            MainActor.assumeIsolated {
                if let action = center.registered[pressed]?.action { center.perform?(action) }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
