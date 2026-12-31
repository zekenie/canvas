import Canvas
import LanguageModels

/// What a prompt's model and effort rows say: what it would be asked with, by the models last listed. The card's height follows from it (no
/// effort row for a model that takes none), so it's a layout input.
struct PromptSettings: Hashable, Sendable {
    static let key = LayoutInputKey<PromptSettings>("prompts.settings")

    /// The model a prompt that names none runs on.
    static let defaultModel = "claude-sonnet-5-6"

    /// The models it runs on, once each.
    var models: [String]
    /// The efforts every one of them takes, least first; empty where one takes none.
    var efforts: [String]
    /// What it's asked at; nil where no effort is common to them.
    var effort: String?
    /// Those of `models` that are no longer to be had.
    var retired: [String]

    init(_ prompt: PromptCard, catalog: ModelCatalog) {
        var seen: Set<String> = []
        let named = prompt.models.filter { seen.insert($0).inserted }
        models = named.isEmpty ? [Self.defaultModel] : named
        // A model the sign-in's own list hasn't is gone; the app's list says nothing of those it leaves out.
        retired = catalog.isComplete ? models.filter { catalog[$0] == nil } : []
        let known = models.compactMap { catalog[$0] }
        efforts = known.reduce(known.first?.efforts ?? []) { common, model in common.filter(model.efforts.contains) }
        let preferred = known.first?.defaultEffort
        effort = efforts.contains(prompt.effort) ? prompt.effort : preferred.flatMap { efforts.contains($0) ? $0 : nil } ?? efforts.first
    }
}
