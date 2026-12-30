import AppKit
import Canvas
import Mentions
import Types

/// Where a note's parts are: its paper, its words, and what goes under them (a type's rows).
@MainActor
struct NoteLayout {
    /// The paper: the laid-out frame.
    let frame: CGRect
    /// Where its words are drawn.
    let words: CGRect
    /// Where the rows go; nil with none.
    let block: CGRect?
    /// What a relationship type is drawn as: a pill, not a note (Types'); nil for every other note. Its frame is the capsule's.
    let pill: TypePill?

    /// With no rows, the stored frame and its words inset by the padding, nothing measured: the note
    /// as it was drawn before it had any (one that mentions something is as tall as its words need,
    /// `size(of:rows:names:)`). With rows, the frame `size(of:rows:names:)` says, as wide as the note stores, its words at
    /// that width (a line at least while edited), and the rows right under the words. Its words are measured by the names its
    /// mentions show now (`ShapeContext.mentionNames`), a longer one taking more lines. A relationship type (`TypeRows.pill`) is a capsule of the size Types says, centered on the middle of its stored frame, with no words
    /// and no rows (those it keeps are not drawn).
    init(_ shape: ShapeRecord<StickyNote>, in context: ShapeContext) {
        let p = NoteStyle.padding
        guard let rows = context.layoutInput(TypeRows.extent, of: shape) else {
            if let pill = NoteLayout.pill(shape, in: context) {
                frame = NoteLayout.pillFrame(pill, in: shape.frame)
                words = .zero
                self.pill = pill
            } else {
                frame = CGRect(origin: shape.frame.origin, size: NoteLayout.size(of: shape.props, rows: nil, names: context.mentionNames(of: shape.id)))
                words = frame.insetBy(dx: p, dy: p)
                pill = nil
            }
            block = nil
            return
        }
        pill = nil
        let names = context.mentionNames(of: shape.id)
        let size = NoteLayout.size(of: shape.props, rows: rows, names: names)
        let inner = size.width - p * 2
        let height = NoteLayout.wordsHeight(of: shape.props.text, width: inner, rows: rows, names: names)
        frame = CGRect(origin: shape.frame.origin, size: size)
        words = CGRect(x: frame.minX + p, y: frame.minY + p, width: inner, height: height)
        block = CGRect(x: frame.minX + p, y: frame.minY + NoteLayout.blockTop(of: shape.props.text, width: inner, rows: rows, names: names),
                       width: inner, height: rows.height(at: inner))
    }

    /// A note with no rows: its paper, and where its rows would start, as wide as they would be, which is where the line that adds a
    /// value goes (Types'). Its words keep a line while they are edited.
    static func bare(_ shape: ShapeRecord<StickyNote>, in context: ShapeContext, isEdited: Bool) -> BareRows {
        let inner = shape.frame.width - NoteStyle.padding * 2
        // In the letters they are drawn in, which a plain note's few words are big, by the names its mentions show now.
        let names = context.mentionNames(of: shape.id)
        let paper = CGRect(origin: shape.frame.origin, size: size(of: shape.props, rows: nil, names: names))
        let letters = shape.letters(in: CGSize(width: inner, height: paper.height - NoteStyle.padding * 2), names: names)
        let measured = NoteWords.height(of: shape.props.text, width: inner, in: letters, names: names)
        let height = isEdited ? max(measured, letters.oneLineHeight) : measured
        let top = NoteStyle.padding + height + (height > 0 ? NoteStyle.blockGap : 0)
        return BareRows(paper: paper, block: CGRect(x: shape.frame.minX + NoteStyle.padding, y: shape.frame.minY + top, width: inner, height: 0))
    }

    /// What Types says a relationship type is drawn as. A pill has no rows (it is the case of none), so this is asked only
    /// where there are none: a plain note costs one lookup.
    static func pill(_ shape: ShapeRecord<StickyNote>, in context: ShapeContext) -> TypePill? {
        // Only a relationship type is a pill: the mark, one added value, before the layout input, which a frame of type notes
        // zoomed out would otherwise ask of every one.
        guard shape[RelationshipProperty.self] == true else { return nil }
        return context.layoutInput(TypeRows.pill, of: shape)
    }

    /// The capsule's frame about the middle of the box the note stores, so a longer name grows both ways and what is
    /// drawn through it stays put.
    static func pillFrame(_ pill: TypePill, in box: CGRect) -> CGRect {
        CGRect(x: box.midX - pill.size.width / 2, y: box.midY - pill.size.height / 2, width: pill.size.width, height: pill.size.height)
    }

    /// How tall the words over rows are: as measured, and a line at least while the note is edited
    /// (`RowsExtent.wordsLine`), so an empty note's caret sits above its rows rather than under them.
    static func wordsHeight(of text: MentionText, width: CGFloat, rows: RowsExtent, names: [String]? = nil) -> CGFloat {
        let measured = NoteWords.height(of: text, width: width, names: names)
        return rows.wordsLine ? max(measured, NoteStyle.oneLineHeight) : measured
    }

    /// How far under the paper's top the rows start: the padding, the words and the gap under them if there are any. The one
    /// place that says so, for the layout and for a press made at rest that editing moves the rows from under.
    static func blockTop(of text: MentionText, width: CGFloat, rows: RowsExtent, names: [String]? = nil) -> CGFloat {
        let height = wordsHeight(of: text, width: width, rows: rows, names: names)
        return NoteStyle.padding + height + (height > 0 ? NoteStyle.blockGap : 0)
    }

    /// The paper's size: the stored one, no rows, but for a note that mentions something, never too short for its words by the
    /// names they show now (`names`, `ShapeContext.mentionNames`): a shape called something longer since the note was written
    /// takes more lines, and nothing is stored for it, as nothing is for a rename. With rows, as wide as it stores (rows never
    /// widen a note, so a type given to one moves nothing beside it) and as tall as the padding, the words,
    /// the gap, the rows (as tall as they are at this width: a formula takes the lines it needs) and the padding, never under its
    /// least height (the height it was given, else a new note's) nor what it stores.
    static func size(of note: StickyNote, rows: RowsExtent?, names: [String]? = nil) -> CGSize {
        let p = NoteStyle.padding
        guard let rows else {
            guard note.text.mentionsAny, note.frame.width > p * 2 else { return note.frame.size }
            let words = NoteWords.height(of: note.text, width: note.frame.width - p * 2, names: names)
            return CGSize(width: note.frame.width, height: max(note.frame.height, words + p * 2))
        }
        let width = note.frame.width
        let words = wordsHeight(of: note.text, width: width - p * 2, rows: rows, names: names)
        let needed = max(note.leastHeight, p + words + (words > 0 ? NoteStyle.blockGap : 0) + rows.height(at: width - p * 2) + p)
        return CGSize(width: width, height: max(note.frame.height, needed))
    }
}

#if DEBUG
/// How many words have been measured (debug builds), so tests can hold a frame to what changed.
@MainActor
public enum NoteWordsCounts {
    public static var measured = 0
}
#endif

/// How tall a note's words are at a width, kept by what they say, how wide and how big: asked for typed
/// notes, again whenever a type's rows change, and for a plain one the line that adds a value shows on, each
/// frame, so the same words are never measured twice.
@MainActor
enum NoteWords {
    private struct Key: Hashable {
        let text: String
        let width: CGFloat
        let size: CGFloat
        let names: [String]?
    }

    private static var heights: [Key: CGFloat] = [:]
    /// 0 for no text, else the height of its lines at `width` as `NoteStyle.fittedHeight` takes it,
    /// each mention measured as a live pill by the name it holds, or by `names`.
    static func height(of text: MentionText, width: CGFloat, in letters: NoteLetters = .card, names: [String]? = nil) -> CGFloat {
        guard !text.stored.isEmpty, width > 0 else { return 0 }
        let key = Key(text: text.stored, width: width, size: letters.text.font.pointSize, names: names)
        if let kept = heights[key] { return kept }
        if heights.count >= NoteStyle.wordsCacheCapacity { heights.removeAll() }
        #if DEBUG
        NoteWordsCounts.measured += 1
        #endif
        let height = NoteStyle.linesHeight(of: letters.text.measuredString(text, width: width, names: names), inner: width)
        heights[key] = height
        return height
    }
}

#if DEBUG
extension NoteWordsCounts {
    /// Where a note's rows go (debug builds): `NoteLayout.block`, which nothing draws until a type's
    /// rows are, so tests read it here.
    public static func block(of id: ShapeID, in editor: CanvasEditor) -> CGRect? {
        guard let note = editor.document[id]?.typed(as: StickyNote.self) else { return nil }
        return NoteLayout(note, in: editor.shapeContext).block
    }
}
#endif
