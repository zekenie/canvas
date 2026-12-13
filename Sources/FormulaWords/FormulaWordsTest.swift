/// What some words say of a shape that is so or isn't, and that fills no value of it (a rule of its type): how the model is asked for the
/// formula that tells, by whoever the test is for.
public struct FormulaWordsTest: Sendable {
    /// What the system prompt says of it, after what it says of any words.
    let prompt: String
    /// What it is for, as the request says it where it says what a formula fills.
    let fills: String
    /// The formula that told before the words were changed, as a person would type it; empty for none.
    let had: String

    public init(prompt: String, fills: String, had: String = "") {
        self.prompt = prompt
        self.fills = fills
        self.had = had
    }
}
