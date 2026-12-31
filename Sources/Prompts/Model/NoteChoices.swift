import AppKit
import Canvas
import Mentions
import TextEditing
import Titles

/// What a name can be picked from: the notes and frames of the file, nearest first, a note's fields after a dot, and a new note by what's
/// typed. Read as its list opens, so a key typed there costs the names and never the file.
@MainActor
struct NoteChoices {
    enum Row: Equatable {
        case note(ShapeID, name: String)
        case field(ShapeID, name: String, field: String)
        case new(String)
        /// Of words whose note is gone: a new one of them by its name, and the words typed in their place.
        case again(String), keep
    }

    /// A list left open holds these, and is held by the editor.
    private unowned let editor: CanvasEditor
    let notes: [NamedNote]

    init(_ editor: CanvasEditor, from page: ShapeID) {
        self.editor = editor
        notes = editor.namedNotes(from: page)
    }

    /// The note a name typed whole means, or the note and the field after its dot; nil for no such name, and for two equally near.
    func resolve(_ typed: String) -> (note: NamedNote, field: String?)? {
        let same = notes.called(typed)
        if same.count == 1 { return (same[0], nil) }
        guard same.isEmpty, let (note, field) = dotted(typed), let found = editor.noteFields(note.id).first(where: { $0.name.caseInsensitiveCompare(field) == .orderedSame })
        else { return nil }
        return (note, found.name)
    }

    /// Whether two notes are as near by this name.
    func isTied(_ typed: String) -> Bool { notes.called(typed).count > 1 }

    /// The note before a dot, and what's typed after it.
    private func dotted(_ typed: String) -> (NamedNote, String)? {
        for dot in typed.indices.reversed() where typed[dot] == "." {
            let same = notes.called(String(typed[..<dot]))
            if same.count == 1 { return (same[0], String(typed[typed.index(after: dot)...])) }
        }
        return nil
    }

    /// `first` is the one a use has now, which is listed first until something else is typed.
    func rows(for typed: String, first: ShapeID? = nil) -> [(row: Row, item: CaretListItem)] {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        if notes.called(typed).isEmpty, let (note, field) = dotted(typed) {
            return ranked(editor.noteFields(note.id), matching: field) { $0.name }.map { found, matched in
                (.field(note.id, name: note.name, field: found.name), CaretListItem(found.name, matched: matched, symbol: "quote.opening", detail: found.value))
            }
        }
        var notes = self.notes
        if let first, let at = notes.firstIndex(where: { $0.id == first }) { notes.insert(notes.remove(at: at), at: 0) }
        // Nearest first, the best match first among those as near.
        var found: [(row: Row, item: CaretListItem)] = typed.isEmpty
            ? notes.prefix(NoteListStyle.shown).map { item($0, matched: []) }
            : notes.enumerated().compactMap { index, note in MentionMatcher.match(typed, in: note.name).map { (index, note, $0) } }
                .sorted { ($0.1.nearness, $1.2.score, $0.0) < ($1.1.nearness, $0.2.score, $1.0) }.prefix(NoteListStyle.shown).map { item($0.1, matched: $0.2.matched) }
        if !typed.isEmpty, self.notes.called(typed).isEmpty {
            found.append((.new(typed), CaretListItem(NoteListStyle.newNote(typed), symbol: "plus", separated: false, isAction: true)))
        }
        return found
    }

    /// Those of some things whose words match, the best first; all of them, as they come, for no words.
    private func ranked<T>(_ things: [T], matching typed: String, by words: (T) -> String) -> [(T, [Range<Int>])] {
        guard !typed.isEmpty else { return things.map { ($0, []) } }
        return things.enumerated().compactMap { index, thing in MentionMatcher.match(typed, in: words(thing)).map { (index, thing, $0) } }
            .sorted { ($0.2.score, $1.0) > ($1.2.score, $0.0) }.map { ($0.1, $0.2.matched) }
    }

    /// A note's row: its name, and its first words after it.
    func item(_ note: NamedNote, matched: [Range<Int>] = []) -> (row: Row, item: CaretListItem) {
        let record = editor.file.record(note.id), isFrame = record.map(editor.registry.isContainer) == true
        var words = ""
        if isFrame, let board = editor.file.board(containing: note.id) {
            words = NoteListStyle.notes(editor.file[board].contents(of: note.id, containingKinds: editor.registry.containingKinds).count)
        } else if let record {
            words = editor.wordsBesideName(of: record).prefix(NoteListStyle.longestDetail * 2).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        if words.count > NoteListStyle.longestDetail { words = words.prefix(NoteListStyle.longestDetail).trimmingCharacters(in: .whitespaces) + "…" }
        // Where a row is too narrow the words go first, then the name.
        let board = note.board.map(editor.boardName)
        if let board { words = NoteListStyle.on(board, words) }
        return (.note(note.id, name: note.name), CaretListItem(note.name, matched: matched, symbol: isFrame ? "rectangle.dashed" : "note.text",
                                                               detail: words.isEmpty ? nil : words, detailKeeps: board?.count ?? 0))
    }
}

@MainActor
enum NoteListStyle {
    static let metrics = CaretListMetrics(width: 260, widest: 400, rowHeight: 24, rowsShown: 8, offset: 4)
    static let label = "Notes"
    static let nothing = "No notes"
    static let shown = 20
    static let longestDetail = 40
    static func newNote(_ name: String) -> String { "New note “\(name)”" }
    static let withTheseWords = "with these words"
    static func on(_ board: String, _ words: String) -> String { words.isEmpty ? board : "\(board) › \(words)" }
    static func notes(_ count: Int) -> String { count == 1 ? "1 note" : "\(count) notes" }
}
