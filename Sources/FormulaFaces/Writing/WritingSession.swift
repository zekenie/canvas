import AppKit
import Canvas
import CanvasRPC
import Formulas
import Types

/// What a card of the field is called while it is open: the key of the undo step it holds.
struct WritingCard: Hashable, Sendable {
    let id = UUID()
}

/// One field open over a cell: what it is about, what was there as it opened, and what has been typed since. Only `InPlaceWriting`
/// changes it.
@MainActor
final class WritingSession {
    /// What the field is for.
    enum Role: Equatable {
        /// A value or a formula that stands somewhere: typed over, or its formula changed.
        case cell
        /// The next value of a shape, or the next field of a type: a name, then a value or a formula or a kind.
        case new
        /// What a value of the shape's own is called.
        case name
        /// A short list and nothing else: the shapes that say something over a type's formula, or a choice's options.
        case list
    }

    let role: Role
    let opening: FormulaOpening
    let card = WritingCard()
    let view: WritingView
    /// The shape the cell is on, and the value's key: `""` for the next value.
    let shape: ShapeID
    var slot: String
    /// The type whose formula or whose next field it is, for what all its shapes have.
    var giver: ShapeID?
    var isFormula = false
    /// It began as a formula with nothing in it: Delete in nothing turns it back into a value.
    var isFresh = false
    /// What is typed as the value may mention shapes: it is text, or of the shape's own.
    var takesMentions = false

    // What was there as it opened, which emptying the field goes back to.
    var before = HeldValue()
    var fieldBefore: FieldBefore?
    /// Where the value stands among the shape's own.
    var typing: OwnValueTyping?
    var openedText = ""
    /// What the file says where it writes, as it last wrote it, or as a row tried on the board left it: anything else is somebody else's.
    var wrote = HeldValue()

    // What has been typed: a value in the stored form of mention text, a formula and a field's kind as they are.
    var text = ""
    var name = ""
    /// The name is the likely one, or what the formula reads, and gives way to one that is typed.
    var isNameOffered = false
    /// The line holds what was left with no name yet, which adding it takes away.
    var holdsLeft = false
    var problem: FormulaProblem?
    /// A slip has been said: Return asked, or it was left so.
    var isSaid = false
    /// Why the name can't be had, said by the field.
    var taken: String?
    /// The name was changed on this shape: what is left is the list of the others.
    var isRenamed = false
    /// The keyboard is in the name, not in what follows it.
    var isInName = false
    /// On a type, the options of a choice are being typed, after its kind was picked.
    var isChoosing = false
    /// What was last told VoiceOver of what is wrong, so it is told once.
    var said: String?
    /// The field is closing: nothing typed is read any more.
    var isEnding = false

    // The list by it: what it offers, what it shows (why something can't be kept goes before what it offers), and the row that is lit.
    var choices: [WritingChoice] = []
    var listed: [WritingChoice] = []
    var lit: Int?
    /// Puts back what the lit row tried on the board.
    var putBack: (@MainActor () -> Void)?

    /// What the formula comes to, as it is said at the right.
    var answered = ""

    // Suggesting: what the shape answers to, the formulas in words made of it, what each comes to, and what the model is asked.
    /// The shape a formula is tried on: the one it is for, or, for a type's, the one of its shapes with the most to read, once that is known.
    var sample: ShapeID? { giver == nil ? shape : facts?.sample }
    var facts: SuggestionFacts?
    var factsTask: Task<Void, Never>?
    /// The wait for the file to be still, after which what the list is made from is read again.
    var freshening: ScheduledTask?
    /// The shapes of the file by title, and whether it has changed since they were read.
    var titles: FileTitles?
    var areTitlesOld = false
    var titlesTask: Task<Void, Never>?
    /// What of them was last asked for as near a word, what was last found and for which question, and the question while it is out.
    struct NearAsked: Equatable {
        let word: String
        let wanted: FileTitles.Wanted
    }
    var nearAsked: NearAsked?
    var near: (asked: NearAsked, found: FileTitles.Near)?
    var nearTask: Task<Void, Never>?
    var ideas: [Idea] = []
    var ideasKey = ""
    /// What the formulas listed come to and what the queries in the text find, by their text, which of them have been asked of the file as it
    /// is, and how many questions are out.
    var answers: [String: SuggestedAnswer] = [:]
    var found: [String: [ShapeID]] = [:]
    var asked: Set<String> = []
    var answering = 0
    /// The name the line had before that of the lit row stood in it.
    struct Lent {
        let name: String
        let isOffered: Bool
    }
    var lent: Lent?
    /// Several values where one goes, as the formula typed came to it, and the text it was told of.
    var many: FormulaProblem?
    var evaluating: Task<Void, Never>?
    /// The text being worked out, until it has landed.
    var evaluatingText: String?
    /// The last text that read, which the board stays lit by while a word is half written.
    var lastGood = ""
    /// Escape shut the list: typing opens it again.
    var isListShut = false
    /// Words are out with the model, and what it said of them where it could not.
    var words: Task<Void, Never>?
    var isAsking: Bool { words != nil }
    var askFailure: String?
    /// The value the pointer or ⌥Tab is on, and the name a click would write.
    var pointed: Pointed?
    var aiming: Task<Void, Never>?
    /// The value a name is being worked out for, until it has landed.
    var aimingCell: FormulaCell?
    /// The values ⌥Tab goes over, and the one it is on.
    var aimWalk: [FormulaCell] = []
    var aimAt: Int?
    /// What lit as the lit row, to tell that the rows were made again under it.
    var litWords: String?
    /// The question what the formula would come to, while it is out.
    var asking: Task<Void, Never>?
    /// The wait for a pause in the typing.
    var pause: ScheduledTask?

    /// World units: the place it is over, how large its words are, and how far inside it they begin.
    var anchor: CGRect
    var wordsSize: CGFloat
    var wordsInset: CGFloat
    /// The rect it was opened over, from its shape's top-left: it goes along with the shape.
    var offset: CGPoint?
    var stepName: String?

    init(role: Role, opening: FormulaOpening, standing: Standing, hasName: Bool = false) {
        self.role = role
        self.opening = opening
        shape = opening.cell.shape
        slot = opening.cell.slot
        anchor = standing.anchor
        wordsSize = standing.wordsSize
        wordsInset = standing.wordsInset
        offset = standing.offset
        view = WritingView(look: .small, hasName: hasName)
    }

    /// Where the words of a cell are, in world units.
    struct Standing {
        var anchor: CGRect
        var wordsSize: CGFloat
        var wordsInset: CGFloat
        var offset: CGPoint?
    }

    var isEmpty: Bool { text.trimmed.isEmpty }

    /// What is typed is a value, kept as mention text in its stored form.
    private var isValue: Bool { !isFormula && giver == nil }

    /// What the field's text says now, as `text` has it.
    var typed: String { isValue ? view.entry.stored : view.entry.string }

    /// Shows `text` in the field, the caret so many characters from its end.
    func showText(selectingAll all: Bool = false, fromEnd: Int = 0) {
        if isValue { view.entry.show(stored: text, selectingAll: all, fromEnd: fromEnd) } else { view.entry.show(text, selectingAll: all, fromEnd: fromEnd) }
    }

    /// The list has the keyboard, and picking a row of it is the end of it.
    var isList: Bool { role == .list || isRenamed }
}

/// A row of a list by a field, and what it does when it is picked or lit.
struct WritingChoice {
    var row: WritingRow
    /// The whole formula it stands for, which is lit while the row is.
    var formula: String?
    /// What a value made of it would be called, which stands in the line's name while the row is lit.
    var name: String?
    /// What it comes to, said at the field's right while the row is lit.
    var answer: String?
    var pick: (@MainActor () -> Void)?
    /// Tried on the board while the row is lit; what it returns puts it back.
    var tries: (@MainActor () -> (@MainActor () -> Void))?

    init(_ words: String, about: String = "", hint: String? = nil, pick: @escaping @MainActor () -> Void, tries: (@MainActor () -> (@MainActor () -> Void))? = nil) {
        row = WritingRow(words: words, about: about, hint: hint)
        self.pick = pick
        self.tries = tries
    }

    init(row: WritingRow, formula: String? = nil, name: String? = nil, answer: String? = nil, pick: @escaping @MainActor () -> Void, tries: (@MainActor () -> (@MainActor () -> Void))? = nil) {
        self.row = row
        self.formula = formula
        self.name = name
        self.answer = answer
        self.pick = pick
        self.tries = tries
    }

    /// A line that says something and can't be picked.
    init(note words: String) { row = WritingRow(words: words, isNote: true) }

    /// A line over the rows that says whose they are, in the corner.
    init(heading words: String) { row = WritingRow(words: words, isNote: true, isHeading: true) }
}

/// What the field and its lists say.
enum WritingWords {
    static let name = FieldWords.valueName
    static let formula = "formula"
    static let options = "low, medium, high"
    static func isNoKind(_ text: String) -> String { "“\(text)” isn’t a kind of value." }
    static func renameToo(_ others: [String]) -> String { others.count == 1 ? "Rename it on \(others[0]) too" : "Rename it on the other \(others.count) too" }
    static let onlyHere = "Only here"
    static func useForAll(_ shapes: [String]) -> String { shapes.count == 1 ? "Use the formula for \(shapes[0])" : "Use the formula for all \(shapes.count)" }
    static func keep(_ count: Int) -> String { count == 1 ? "Keep it as it is" : "Keep the \(count) as they are" }
    static func typedOver(_ name: String) -> String { "\(name), typed over" }
    static func kind(of name: String) -> String { "Kind of \(name)" }
    static let value = "Value"
    /// What `/value` is given, as the list of commands says it: the way of typing one that always reads as a name and a value.
    static let valueArgument = "name: value"
    static let nameField = "Name"
    static let interpreting = "Interpreting…"
    static func ask(_ words: String) -> String { "✦ " + words }
    /// How a query of the shapes a formula is about starts.
    static let queryStarts = [(text: ":is-a(\"", about: "of a type"), (text: ":edge-to(:scope)", about: "points at it"), (text: ":start-of(", about: "arrows’ start"),
                              (text: ":scope > *", about: "directly inside")]
    static let scope = "the shape the formula is for"
}
