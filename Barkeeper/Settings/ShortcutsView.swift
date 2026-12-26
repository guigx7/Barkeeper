import SwiftUI

struct ShortcutsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var hotKeys: HotKeyCenter
    @ObservedObject var groups: GroupStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Shortcuts", subtitle: "These work in every app.")

            SettingsCard {
                ForEach(ShortcutAction.fixed, id: \.self) { action in
                    SettingsRow(label: action.title, detail: action.detail, symbol: action.symbol,
                                showsDivider: action != ShortcutAction.fixed.last) { recorder(action) }
                }
            }

            if !groups.groups.isEmpty {
                SettingsCard(title: "Open a Group") {
                    ForEach(groups.groups) { group in
                        SettingsRow(label: group.title.isEmpty ? "Untitled group" : group.title,
                                    symbol: group.symbol ?? "square.stack.3d.up",
                                    showsDivider: group.id != groups.groups.last?.id) { recorder(.openGroup(group.id)) }
                    }
                }
            }
        }
    }

    private func recorder(_ action: ShortcutAction) -> some View {
        ShortcutRecorder(combo: Binding(get: { prefs.shortcuts[action.id] }, set: { prefs.setShortcut($0, for: action) }),
                         isRejected: hotKeys.rejected.contains(action)) { hotKeys.isPaused = $0 }
    }
}

private extension ShortcutAction {
    var title: String {
        switch self {
        case .search: "Search menu bar items"
        case .toggleHidden: "Show / hide hidden items"
        case .showAlwaysHidden: "Show Always Hidden items"
        case .openGroup: "Open group"
        }
    }

    var detail: String? {
        switch self {
        case .search: "Type a name and press Return to open the item's menu."
        case .toggleHidden: "In the Barkeeper Bar, use the arrow keys and Return."
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .search: "magnifyingglass"
        case .toggleHidden: "eye"
        case .showAlwaysHidden: "eye.trianglebadge.exclamationmark"
        case .openGroup: "square.stack.3d.up"
        }
    }
}
