import Canvas
import Palette

/// What the formula's pill says, apart from how it is laid out and where it stands.
struct PillContent: Equatable, Sendable {
    enum Voice: Equatable, Sendable {
        /// The formula as it is written, the part that is wrong (a slip) marked.
        case formula(String, wrong: Range<Int>?)
        /// Why there is no answer, in words: a loop, trouble in what was read.
        case message(String)
    }

    let voice: Voice
    /// The names the formula reads, in order, where there is more than one: each can be asked about alone.
    var names: [Range<Int>] = []
    /// A value of the shape's own that the formula reads and that stands nowhere on the board, said after its name.
    var alsos: [Range<Int>: String] = [:]
    /// The type whose chip the pill stands after, in its tint; nil where the shape's own formula is what it says, or why there is no answer.
    var giver: ShapeID?
    /// A dot of a color before the words that name it, by where in the formula those begin: a formula that gives a color says which.
    var dots: [Int: Tone] = [:]
    /// The arrow that closes the loop it says: pressed, the pill selects it.
    var closing: ShapeID?
}

extension PillContent.Voice {
    /// What it says, without the `=` before a formula.
    var words: String {
        switch self {
        case .formula(let text, _): text
        case .message(let words): words
        }
    }

    var isMessage: Bool { if case .message = self { true } else { false } }
}
