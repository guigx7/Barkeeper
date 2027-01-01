import AppKit
import UniformTypeIdentifiers

/// Exports and imports everything the user configured, as a property list.
enum Backup {
    enum BackupError: Error, LocalizedError {
        case notABackup, newerVersion
        var errorDescription: String? {
            switch self {
            case .notABackup: L("This file is not a Barkeeper backup.")
            case .newerVersion: L("This backup was made by a newer version of Barkeeper.")
            }
        }
    }

    static let version = 1
    /// Set by an import: arrange the bar on the next launch.
    static let organizeAfterLaunchKey = "organizeAfterLaunch"
    private static let versionKey = "barkeeperBackup"

    private static var keys: [String] {
        Preferences.allKeys + [ProfileStore.key, GroupStore.key, SpacerItems.key]
    }

    static func data(from defaults: UserDefaults) throws -> Data {
        var values: [String: Any] = [versionKey: version]
        for key in keys { values[key] = defaults.object(forKey: key) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }

    /// Checks the whole file before changing anything.
    static func restore(_ data: Data, to defaults: UserDefaults) throws {
        guard let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let fileVersion = values[versionKey] as? Int else { throw BackupError.notABackup }
        guard fileVersion <= version else { throw BackupError.newerVersion }
        func check<T: Decodable>(_ key: String, _ type: T.Type, _ isValid: (T) -> Bool = { _ in true }) throws {
            guard let value = values[key] else { return }
            guard let data = value as? Data, let decoded = try? JSONDecoder().decode(type, from: data), isValid(decoded) else {
                throw BackupError.notABackup
            }
        }
        try check(ProfileStore.key, ProfileBook.self) { $0.isValid }
        try check(GroupStore.key, [MenuBarGroup].self) { Set($0.map(\.id)).count == $0.count }
        for key in keys { defaults.set(values[key], forKey: key) }
    }

    // MARK: - Panels

    @MainActor
    static func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Barkeeper Backup.plist"
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data(from: .standard).write(to: url) } catch { NSAlert(error: error).runModal() }
    }

    @MainActor
    static func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let confirm = NSAlert()
        confirm.messageText = L("Replace all Barkeeper settings?")
        confirm.informativeText = L("Your profiles, groups and preferences are replaced by the ones in the backup. Barkeeper reopens to apply them.")
        confirm.addButton(withTitle: L("Replace"))
        confirm.addButton(withTitle: L("Cancel"))
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        do {
            try restore(Data(contentsOf: url), to: .standard)
            UserDefaults.standard.set(true, forKey: organizeAfterLaunchKey)
            relaunch()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Opens this copy of the app again once it has quit.
    @MainActor
    private static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec open \"$2\"", "sh",
                          String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do { try task.run() } catch { Log.app.error("Relaunch failed: \(error.localizedDescription, privacy: .public)") }
        NSApp.terminate(nil)
    }
}
