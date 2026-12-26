import SwiftUI

struct BarView: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Barkeeper Bar", subtitle: "A bar below the menu bar for hidden items. Useful on screens with a notch.")

            SettingsCard(footnote: "Right-click an item in the bar to right-click it in the menu bar. Opened with a shortcut, use the arrow keys and Return.") {
                SettingsRow(label: "Use the Barkeeper Bar for hidden items",
                            detail: "When off, hidden items expand in the menu bar itself.",
                            symbol: "rectangle.topthird.inset.filled", showsDivider: false) {
                    Toggle("", isOn: $prefs.useBarkeeperBar).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(label: "Only on screens with a notch", indented: true, showsDivider: false) {
                    Toggle("", isOn: $prefs.barOnlyOnNotch).labelsHidden().toggleStyle(.switch)
                        .disabled(!prefs.useBarkeeperBar)
                }
                SettingsRow(label: "Show items to the right when there's no room",
                            detail: "A clicked item that would land behind the notch goes after the shown items.",
                            indented: true, showsDivider: false) {
                    Toggle("", isOn: $prefs.showItemsToRight).labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }
}
