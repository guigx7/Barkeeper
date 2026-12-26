import SwiftUI

struct GesturesView: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Gestures", subtitle: "What the pointer does on the menu bar.")

            SettingsCard(title: "Show Hidden Items") {
                SettingsRow(label: "Hover over empty menu bar space",
                            detail: "They hide again when the pointer leaves the menu bar.",
                            symbol: "cursorarrow.motionlines",
                            showsDivider: false) {
                    Toggle("", isOn: $prefs.revealOnHover).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(label: "Delay", indented: true, showsDivider: false) {
                    HStack(spacing: 10) {
                        Slider(value: $prefs.hoverDelay, in: 0...1, step: 0.1).frame(width: 160)
                        Text(String(format: "%.1f s", prefs.hoverDelay))
                            .monospacedDigit().foregroundStyle(.secondary)
                            .fixedSize().frame(width: 36, alignment: .trailing)
                    }
                    .disabled(!prefs.revealOnHover)
                }
            }

            SettingsCard(title: "Menu Bar Actions",
                         footnote: "Switching desktops uses the shortcuts in System Settings → Keyboard → Keyboard Shortcuts → Mission Control.") {
                SettingsRow(label: "Click on empty space",
                            detail: "Away from menu bar items, app menus and the notch.",
                            symbol: "cursorarrow.click", showsDivider: false) { EmptyView() }
                ForEach(Preferences.ClickButton.allCases) { button in
                    ActionRow(title: button.title, action: Binding(
                        get: { prefs.clickActions[button] ?? Preferences.BarAction.none },
                        set: { prefs.clickActions[button] = $0 }))
                }
                Divider().padding(.horizontal, Metrics.inset).padding(.vertical, 4)
                SettingsRow(label: "Scroll or swipe",
                            detail: "Anywhere on the menu bar, with a mouse wheel or a trackpad.",
                            symbol: "scroll", showsDivider: false) { EmptyView() }
                ForEach(Preferences.ScrollDirection.allCases) { direction in
                    ActionRow(title: direction.title, action: Binding(
                        get: { prefs.scrollActions[direction] ?? Preferences.BarAction.none },
                        set: { prefs.scrollActions[direction] = $0 }))
                }
            }
        }
    }
}

/// One click or scroll gesture and the action it runs.
private struct ActionRow: View {
    let title: String
    @Binding var action: Preferences.BarAction

    var body: some View {
        SettingsRow(label: title, indented: true, showsDivider: false) {
            Picker("", selection: $action) {
                ForEach(Preferences.BarAction.allCases) { option in
                    if option.startsGroup { Divider() }
                    Text(L(option.title)).tag(option)
                }
            }
            .labelsHidden()
            .frame(width: 210)
        }
    }
}
