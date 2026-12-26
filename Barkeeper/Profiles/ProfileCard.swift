import SwiftUI

/// Picks, names and removes layout profiles (Menu Bar Layout).
struct ProfileCard: View {
    @ObservedObject var profiles: ProfileStore
    @State private var name = ""
    @State private var naming: Naming?
    @State private var confirmingDelete = false

    private enum Naming { case new, rename }

    /// Connected displays, plus the one chosen before even if it is away.
    private var displays: [String] {
        var names = NSScreen.screens.map(\.localizedName)
        if let chosen = profiles.book.active.displayName { names.append(chosen) }
        return Array(Set(names)).sorted()
    }

    var body: some View {
        SettingsCard(title: "Profile", footnote: "To use a profile with a Focus, add a Barkeeper filter to it in System Settings → Focus.") {
            SettingsRow(label: "Active profile", detail: "Each profile keeps its own arrangement.", symbol: "person.crop.rectangle.stack") {
                Picker("", selection: Binding(get: { profiles.book.activeID }, set: { profiles.select($0) })) {
                    ForEach(profiles.book.profiles) { Text(verbatim: $0.name).tag($0.id) }
                }
                .labelsHidden().fixedSize()
                Menu {
                    Button("New Profile…") { name = ""; naming = .new }
                    Button("Rename…") { name = profiles.book.active.name; naming = .rename }
                    Divider()
                    Button("Delete Profile", role: .destructive) { confirmingDelete = true }
                        .disabled(profiles.book.profiles.count < 2)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(L("Profile actions"))
            }
            SettingsRow(label: "Use when connected to", indented: true, showsDivider: false) {
                Picker("", selection: Binding(get: { profiles.book.active.displayName }, set: { profiles.setDisplay($0) })) {
                    Text("No display").tag(String?.none)
                    Divider()
                    ForEach(displays, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                }
                .labelsHidden().fixedSize()
            }
        }
        .alert(naming == .rename ? L("Rename Profile") : L("New Profile"),
               isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button(naming == .rename ? L("Rename") : L("Create")) { [naming] in save(naming) }
        } message: {
            if naming == .new { Text("It starts as a copy of the current arrangement.") }
        }
        .confirmationDialog(L("Delete “%@”?", profiles.book.active.name), isPresented: $confirmingDelete) {
            Button("Delete Profile", role: .destructive) { profiles.remove(profiles.book.activeID) }
        }
    }

    private func save(_ naming: Naming?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if naming == .rename { profiles.rename(trimmed) } else { profiles.add(name: trimmed) }
    }
}
