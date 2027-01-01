import SwiftUI

struct GeneralView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var updater: Updater
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "General")

            SettingsCard(footnote: loginItem.lastError) {
                SettingsRow(label: "Start at login",
                            detail: loginItem.needsApproval
                                ? "Allow Barkeeper in System Settings → General → Login Items."
                                : "Opens automatically every time you log in.",
                            symbol: "laptopcomputer", showsDivider: false) {
                    if loginItem.needsApproval {
                        Button("Open Settings…") { loginItem.openSystemSettings() }
                    }
                    Toggle("", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
                        .labelsHidden().toggleStyle(.switch)
                }
            }

            SettingsCard(title: "Hiding") {
                SettingsRow(label: "Automatically rehide",
                            detail: "Hide revealed items again when you click outside the menu bar.",
                            symbol: "eye.slash", showsDivider: false) {
                    Toggle("", isOn: $prefs.autoRehide).labelsHidden().toggleStyle(.switch)
                }
            }

            SettingsCard(title: "Clicks on the Barkeeper icon",
                         footnote: "Automatic follows the Barkeeper Bar page, like a plain click. In the menu bar, Always Hidden items appear together with the Hidden ones.") {
                ForEach(IconClick.Modifier.allCases) { modifier in
                    IconClickRow(modifier: modifier, click: Binding(
                        get: { prefs.iconClicks[modifier] ?? modifier.standard },
                        set: { prefs.iconClicks[modifier] = $0 }))
                }
            }

            SettingsCard(title: "Updates", footnote: "Checking connects to GitHub. Besides that, Barkeeper only uses the network when you run the speed test.") {
                SettingsRow(label: "Check for updates automatically", symbol: "arrow.triangle.2.circlepath", showsDivider: false) {
                    Button("Check Now") { updater.check() }
                    Toggle("", isOn: Binding(get: { updater.checksAutomatically }, set: { updater.checksAutomatically = $0 }))
                        .labelsHidden().toggleStyle(.switch)
                }
            }

            SettingsCard(title: "Backup") {
                SettingsRow(label: "Settings, profiles and groups",
                            detail: "Save them to a file, or bring them from another Mac.",
                            symbol: "externaldrive", showsDivider: false) {
                    Button("Export…") { Backup.export() }
                    Button("Import…") { Backup.importFile() }
                }
            }
        }
        .onAppear { loginItem.refresh() }
    }
}

/// What one kind of click on the Barkeeper icon shows, and where.
private struct IconClickRow: View {
    let modifier: IconClick.Modifier
    @Binding var click: IconClick

    var body: some View {
        SettingsRow(label: modifier.title, symbol: modifier.symbol, showsDivider: false) {
            Picker("", selection: $click.action) {
                ForEach(IconClick.Action.allCases) { action in
                    if action == .search { Divider() }
                    Text(L(action.title)).tag(action)
                }
            }
            .labelsHidden()
            .frame(width: 170)
            Picker("", selection: $click.place) {
                ForEach(IconClick.Place.allCases) { Text(L($0.title)).tag($0) }
            }
            .labelsHidden()
            .frame(width: 170)
            .disabled(!click.action.showsItems)
        }
    }
}
