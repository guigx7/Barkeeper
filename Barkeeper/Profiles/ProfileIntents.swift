import AppIntents

/// A layout profile, for Focus settings and the Shortcuts app.
struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Layout Profile"
    static let defaultQuery = ProfileQuery()

    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProfileQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ProfileEntity] {
        ProfileStore.load()?.profiles.map { ProfileEntity(id: $0.id, name: $0.name) } ?? []
    }
}

/// System Settings → Focus → a Focus → Add Filter → Barkeeper.
struct ProfileFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Use Layout Profile"
    static let description: IntentDescription? = "Arranges the menu bar with a layout profile while this Focus is on."

    @Parameter(title: "Profile")
    var profile: ProfileEntity?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(profile?.name ?? "—")")
    }

    /// Runs when the Focus turns on, and with no profile when it turns off.
    @MainActor
    func perform() async throws -> some IntentResult {
        AppServices.shared?.profiles.focusChanged(to: profile?.id)
        return .result()
    }
}

struct SwitchProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Layout Profile"
    static let description: IntentDescription? = "Arranges the menu bar with a layout profile."

    @Parameter(title: "Profile")
    var profile: ProfileEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppServices.shared?.profiles.select(profile.id)
        return .result()
    }
}
