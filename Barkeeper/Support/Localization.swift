import Foundation

/// Localized text for a key, which is the English text itself. Text without a translation (item
/// names, user input) comes back unchanged, so components can pass any string through it.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Localized format string with arguments.
func L(_ format: String, _ arguments: CVarArg...) -> String {
    String(format: L(format), arguments: arguments)
}
