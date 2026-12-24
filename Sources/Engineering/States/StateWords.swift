import AppKit
import Canvas
import Palette
import TextEditing
import Titles

/// What a state says, set in lines: its name, then its words under it, the one text the card draws, its editor holds and Find reads
/// the places of, so none of it moves as editing starts. Kept by what it says: a board of thousands sets each once.
@MainActor
struct StateWords {
    /// The name and, on lines of their own after it, the words; a name that isn't there yet is `State`, faint.
    let text: NSAttributedString
    /// The room its lines take.
    let size: CGSize

    /// What a state says, and how: struck through where it's going, a line kept for words about to be typed.
    struct Said: Hashable {
        var name: String?
        var words: String
        var isRemoved = false
        var waits = false
    }

    private static let capacity = 4096
    private static var kept: [Said: StateWords] = [:]

    static func of(_ said: Said) -> StateWords {
        if let found = kept[said] { return found }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let made = StateWords(said)
        kept[said] = made
        return made
    }

    private init(_ said: Said) {
        let text = NSMutableAttributedString(string: said.name ?? StateStyle.label, attributes: Self.name(said.name == nil ? NSColor(StateStyle.placeholderInk) : nil))
        if said.isRemoved, said.name != nil {
            text.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: NSColor(DiffStyle.ink(.removed))],
                               range: NSRange(location: 0, length: text.length))
        }
        if !said.words.isEmpty || said.waits {
            text.append(NSAttributedString(string: "\n", attributes: Self.name()))
            text.append(NSAttributedString(string: said.words, attributes: Self.words))
        }
        self.text = text
        let bounds = text.boundingRect(with: CGSize(width: StateStyle.mostWordsWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
        // The empty line words are about to be typed on is as tall as theirs, not as the break before it.
        let height = said.words.isEmpty && said.waits ? Self.of(Said(name: said.name, words: " ")).size.height : bounds.height.rounded(.up)
        size = CGSize(width: min(bounds.width.rounded(.up), StateStyle.mostWordsWidth), height: height)
    }

    /// How big a card that says this is, with room for a mark's sign or without.
    func cardSize(isSigned: Bool) -> CGSize {
        CGSize(width: max(StateStyle.leastWidth, Self.inset(isSigned: isSigned) + size.width + StateStyle.inset), height: size.height + 2 * StateStyle.topInset)
    }

    /// Where the words start, from the card's left.
    static func inset(isSigned: Bool) -> CGFloat { isSigned ? StateStyle.signedInset : StateStyle.inset }

    // MARK: How it's set

    static func name(_ color: NSColor? = nil) -> [NSAttributedString.Key: Any] {
        [.font: StateStyle.nameFont, .foregroundColor: color ?? NSColor(KitStyle.ink), .paragraphStyle: nameParagraph]
    }
    static let words: [NSAttributedString.Key: Any] = [.font: StateStyle.wordsFont, .foregroundColor: NSColor(KitStyle.secondaryInk), .paragraphStyle: paragraph(StateStyle.wordsLine)]
    private static let nameParagraph = paragraph(StateStyle.nameLine)

    /// The name as its editor sets it, so its words fall where the card's do (`StateStyle.editorRise`).
    static let typedName: [NSAttributedString.Key: Any] = name().merging([.paragraphStyle: paragraph(StateStyle.nameLine, after: StateStyle.editorRise)]) { $1 }

    private static func paragraph(_ line: CGFloat, after: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = after
        style.minimumLineHeight = line
        style.maximumLineHeight = line
        return style
    }

    // MARK: One text

    /// What was typed as one text, in two: its first line, the name, and the rest, its words.
    static func split(_ typed: String) -> (name: String, words: String?) {
        guard let end = typed.firstIndex(where: \.isNewline) else { return (typed, nil) }
        return (String(typed[..<end]), String(typed[typed.index(after: end)...]))
    }

    /// A state's name and words as the one text they're typed in.
    static func joined(name: String?, words: String) -> String { (name ?? "") + (words.isEmpty ? "" : "\n" + words) }

    /// Where UTF-16 `ranges` of the name, or of the words, are drawn, from the text's top left.
    func rects(of ranges: [Range<Int>], inWords: Bool, afterNameOf length: Int) -> [[CGRect]] {
        let start = inWords ? length + 1 : 0
        return StringDrawingLayout(text, width: StateStyle.mostWordsWidth).lineRects(of: ranges.map { NSRange(location: start + $0.lowerBound, length: $0.count) })
    }
}

extension StateWords {
    /// What `state` says at rest, or, edited, with a line for words about to be typed.
    static func of(_ state: ShapeRecord<MachineState>, waits: Bool = false) -> StateWords {
        of(Said(name: TitleProperty.folded(state[TitleProperty.self]), words: state.props.text, isRemoved: state[DiffProperty.self] == .removed, waits: waits))
    }

    /// How big a state that says this is, new and unmarked.
    static func cardSize(named name: String?, words: String = "") -> CGSize { of(Said(name: name, words: words)).cardSize(isSigned: false) }
}
