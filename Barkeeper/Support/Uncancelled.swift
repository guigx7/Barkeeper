/// Runs `work` to the end even if the caller is cancelled. A cancelled task skips every sleep, and a
/// drag without its pauses can leave an item anywhere.
@MainActor
func uncancelled<T: Sendable>(_ work: @escaping @MainActor () async -> T) async -> T {
    await Task { await work() }.value
}
