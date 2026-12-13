// Every string a row, a card or the panel's fields say, in one place: what each says stays one wording
// across the app. The kind words (`Text`, `2 fields`) are `FieldKind.typeLabel`'s.

public enum FieldWords {
    /// A row with nothing in it: `add gift note`, faint italic.
    public static func add(_ name: String) -> String { "add \(name)" }
    /// Where the next value of a shape goes, and on a type the next field of each of its shapes.
    public static let addValue = "add value"
    public static let addField = "add field"
    /// Where the name of a value goes while it has none: amber, since nothing counts it until it has one.
    public static let valueName = "name"
    /// On a type's row, how many shapes say something of their own over its formula.
    public static func typedOver(_ count: Int) -> String { "\(count) typed over" }
    /// What VoiceOver says after a value a formula worked out, and of one whose formula is left half written.
    public static let workedOut = "worked out"
    static let draft = "a formula left half written"
    /// What VoiceOver says of the struck-out answer beside what stands over it: a press goes back to it.
    public static func useFormula(_ answer: String) -> String { "Use the formula’s, \(answer)" }
    /// What VoiceOver calls the field a value's formula is typed in: `average order, formula`.
    public static func formulaOf(_ name: String) -> String { "\(name), formula" }
    /// What an empty line for a value's formula says.
    public static let formula = "formula"
    /// Why a value can't be called this: `It has a cost already.`
    public static func hasAlready(_ name: String) -> String { "It has \(article(before: name)) \(name) already." }
    /// `an average`, `a cost`; and `a unit`, `a user`: a u before one consonant and a vowel is said as you.
    private static func article(before name: String) -> String {
        let letters = Array(name.lowercased().prefix(3)), vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        guard let first = letters.first, vowels.contains(first) else { return "a" }
        return first == "u" && letters.count == 3 && !vowels.contains(letters[1]) && vowels.contains(letters[2]) ? "a" : "an"
    }
    /// `“today” is a word formulas use.`
    static func isAWordOfFormulas(_ name: String) -> String { "“\(name)” is a word formulas use." }
    static let needsALetter = "A name needs a letter or a digit."
    /// Why a second value with no name can't be added.
    static let hasUnnamed = "It has a value with no name already."
    /// What VoiceOver calls a name that a press lets change, and the box it is typed in: `Rename cost`.
    public static func rename(_ name: String) -> String { "Rename \(name)" }
    /// What VoiceOver calls the name a value has not been given yet: a press lets one be typed.
    public static let nameIt = "Name the value"
    /// The rows' spot of a type with no fields.
    public static let noFields = "No fields"
    public static let notSignedIn = "Not signed in"
    public static let settings = "Settings…"
    public static let retry = "Retry"
    public static let other = "Other"
    /// What a row says of a field no control suits.
    public static let editedAsJSON = "edited as JSON in the panel"
    /// The fold of the rows past the first eight: `+12 more`.
    public static func more(_ count: Int) -> String { "+\(count) more" }
    /// The fold of the rows a type builds on: `from Person`.
    public static func from(_ type: String) -> String { "from \(type)" }
    /// The same when more than one type gave them: `from 2 types`.
    public static func fromTypes(_ count: Int) -> String { "from \(count) types" }
    /// `4 fields` (`1 field`).
    public static func fields(_ count: Int) -> String { count == 1 ? "1 field" : "\(count) fields" }
    /// `2 items` (`1 item`).
    public static func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }
    /// What the amber dot by a field's name says to VoiceOver: a value it needs is missing.
    public static let needed = "needed"
    /// A choice left empty, last in its menu.
    public static let none = "None"
}
