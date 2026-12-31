/// What some words are asked to come to where they fill no value a shape answers to (a rule of a type, lines written into a text): how
/// the model is asked for the formula, by whoever it is for.
public struct FormulaWordsTest: Sendable {
    /// What the formula may come to.
    public enum Accepts: Sendable {
        /// Yes or no: the words say something that is so or isn't.
        case yesNo
        /// One value or several, which the model is told to give as a list.
        case several
    }

    /// What the system prompt says of it, after what it says of any words.
    let prompt: String
    /// What it is for, as the request says it where it says what a formula fills.
    let fills: String
    /// The formula there was before the words were changed, as a person would type it; empty for none.
    let had: String
    let accepts: Accepts

    public init(prompt: String, fills: String, had: String = "", accepts: Accepts) {
        self.prompt = prompt
        self.fills = fills
        self.had = had
        self.accepts = accepts
    }
}
