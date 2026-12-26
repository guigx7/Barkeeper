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
                            symbol: "eye.slash") {
                    Toggle("", isOn: $prefs.autoRehide).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(label: "Shift-click the icon to show all items",
                            detail: "Reveals Hidden and Always Hidden items, as long as they fit.",
                            symbol: "shift") {
                    Toggle("", isOn: $prefs.shiftClickShowsAll).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(label: "Option-click the icon shows", symbol: "option", showsDivider: false) {
                    Picker("", selection: $prefs.optionClickItems) {
                        Text("All Hidden").tag(Preferences.OptionClickItems.allHidden)
                        Text("Always Hidden").tag(Preferences.OptionClickItems.alwaysHidden)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            SettingsCard(title: "Updates", footnote: "Checking connects to GitHub. Barkeeper uses the network for nothing else.") {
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
