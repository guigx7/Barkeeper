import SwiftUI

struct AppearanceView: View {
    @ObservedObject var prefs: Preferences
    @State private var choosingIcon = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Appearance")

            SettingsCard(footnote: "The Barkeeper icon always stays visible: it cannot be moved into a hidden section.") {
                HStack(spacing: 12) {
                    IconGlyph(name: prefs.iconSymbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Menu bar icon").font(.system(size: 13))
                        Text("Choose the icon Barkeeper shows in the menu bar.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Choose…") { choosingIcon = true }
                        .popover(isPresented: $choosingIcon, arrowEdge: .bottom) { IconPicker(prefs: prefs) }
                }
                .padding(.horizontal, Metrics.inset)
                .padding(.vertical, 9)
            }
        }
    }
}

/// Every icon as a grid of tiles. Stays open so several can be tried on the real menu bar.
private struct IconPicker: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 8), count: 9), spacing: 8) {
                ForEach(ControlItems.iconChoices, id: \.self) { symbol in
                    IconTileButton(selected: symbol == prefs.iconSymbol) {
                        prefs.iconSymbol = symbol
                    } label: {
                        IconGlyph(name: symbol)
                    }
                    .help(symbol.replacingOccurrences(of: "custom.", with: ""))
                }
            }
            .padding(14)
        }
        .frame(width: 416, height: 340)
    }
}

private struct IconTileButton<Label: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .font(.system(size: 14))
                .frame(width: 36, height: 34)
                .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if selected { return Color.accentColor.opacity(0.18) }
        return Color.primary.opacity(hovering ? 0.10 : 0.05)
    }
}

/// An SF Symbol, or one of Barkeeper's own drawn icons.
struct IconGlyph: View {
    let name: String

    var body: some View {
        if let custom = CustomIcons.image(name) {
            Image(nsImage: custom).renderingMode(.template)
        } else {
            Image(systemName: name)
        }
    }
}
