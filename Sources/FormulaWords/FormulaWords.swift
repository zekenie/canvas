import Canvas

// FormulaWords: a person's words made into a formula by the editor's language model, for whoever is writing one (the field a formula
// is written in asks, and puts the answer where the person typed). The model is the one `--ask` asks, with its settings, told the
// language, the shape's names and what they come to on a sample, and what the file's types say of themselves. What it writes is
// checked as a person's own is, and asked again once with the slip it has. A surface of its own: nothing is kept in the document,
// and nothing is drawn.

extension PluginID {
    public static let formulaWords: PluginID = "formula-words"
}

/// Formulas from words, as a plugin: `editor.formulaWords`. It needs `FormulasPlugin` and `LanguageModelsPlugin`, and without them it
/// answers `unavailable`; it asks with the settings `QueryTranslationPlugin` has, or as the product ships where that isn't listed. The
/// words it asks in are the product's (`Shipped/ask-formula.txt`): `FormulaWordsPlugin()` reads them from the product's own files, which only the product's
/// executables have, and in any other it has none and asks nothing; a test that asks passes words of its own (`init(prompt:)`).
public struct FormulaWordsPlugin: ListedPlugin {
    let prompt: String?

    public init() { prompt = ShippedText.named(Self.promptFile) }

    public init(prompt: String) { self.prompt = prompt }

    /// The product's file this plugin reads (`Shipped/<name>.txt`).
    public nonisolated static let promptFile = "ask-formula"

    /// The tag of what `--ask` is told of the file's types: their fields and relationships (`QueryAskFacts`), which is what a question
    /// is told of them too.
    public nonisolated static let typesTag = "fields"

    public var id: PluginID { .formulaWords }

    public func register(into registrar: inout PluginRegistrar) {
        let prompt = prompt
        registrar.service { FormulaTranslator(prompt: prompt, editor: $0) }
    }
}
