import SwiftUI

struct KeepAwakeView: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Keep Awake", subtitle: "Right-click the Barkeeper icon to start it.")
            SettingsCard {
                SettingsRow(label: "Keep the screen on", detail: "When off, the screen can turn off while your Mac keeps working.",
                            symbol: "display", showsDivider: false) {
                    Toggle(L("Keep the screen on"), isOn: $prefs.awakeKeepsDisplayOn).labelsHidden().toggleStyle(.switch)
                }
            }
            SettingsCard(title: "Icon color", footnote: "The Barkeeper icon takes this color while your Mac is kept awake.") {
                HStack(spacing: 14) {
                    IconGlyph(name: prefs.iconSymbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(prefs.awakeTint.color.map { Color(nsColor: $0) } ?? .white)
                        .frame(width: 44, height: 30)
                        .background(Color.barStrip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                    Text(L(prefs.awakeTint.title)).font(.system(size: 13))
                    Spacer()
                    ForEach(AwakeTint.allCases) { swatch($0) }
                }
                .padding(.horizontal, Metrics.inset)
                .padding(.vertical, 9)
            }
        }
    }

    private func swatch(_ tint: AwakeTint) -> some View {
        let selected = prefs.awakeTint == tint
        return Button { prefs.awakeTint = tint } label: {
            Group {
                if let color = tint.color {
                    Image(systemName: "hexagon.fill").foregroundStyle(Color(nsColor: color))
                } else {
                    Image(systemName: "hexagon").foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 20))
            .overlay { if selected { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(tint == .none ? Color.primary : .white) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L(tint.title))
        .accessibilityLabel(L(tint.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
