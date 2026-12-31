import Canvas
import Connections
import CoreGraphics
import Foundation
import Formulas
import Mentions
import Titles
import Topology

// A note by its name: what `{{name}}` stands for, which note that is from where it's asked, and the formula that keeps to it.

/// A note, or a frame of them, as a page names it.
struct NamedNote: Equatable {
    /// The note or frame itself: a reference counts as its note.
    let id: ShapeID
    let name: String
    /// Nearest first: 0 in the page's skill, 1 on its board, 2 elsewhere in the file.
    let nearness: Int
    /// The board it's on, where that's not the page's.
    let board: BoardID?
    /// Where it stands among the others as near.
    let order: Int

    /// The most of a first line that's taken for a name.
    static let longest = 80
}

/// The formula of one note's words in a page: `{"tone"}`, or a field of it, `{"house style"}.limit`. It keeps to the note by its id, so
/// another called the same changes nothing, and a rename is followed.
struct NoteUse: Equatable {
    let note: ShapeID
    /// As the formula writes it: the note's name when it was put in.
    let name: String
    let field: String?

    /// Nil for any other formula.
    init?(_ formula: FormulaText) {
        var rest = Substring(formula.text)
        guard rest.hasPrefix("{\"") else { return nil }
        rest.removeFirst(2)
        var name = "", isEscaped = false
        while let character = rest.popFirst() {
            if isEscaped {
                name.append(character == "n" ? "\n" : character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if character == "\"" {
                break
            } else {
                name.append(character)
            }
        }
        guard rest.popFirst() == "}", let note = formula.names[name] else { return nil }
        if rest.isEmpty {
            (self.note, self.name, field) = (note, name, nil)
            return
        }
        guard rest.popFirst() == "." else { return nil }
        var said = String(rest)
        if said.count > 1, said.hasPrefix("'"), said.hasSuffix("'") {
            said = String(said.dropFirst().dropLast()).replacingOccurrences(of: "\\'", with: "'").replacingOccurrences(of: "\\\\", with: "\\")
        } else {
            guard !said.isEmpty, said.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " || $0 == "_" }) else { return nil }
        }
        (self.note, self.name, field) = (note, name, said)
    }

    static func formula(_ note: ShapeID, named name: String, field: String? = nil) -> FormulaText {
        var quoted = ""
        for character in name {
            switch character {
            case "\"", "\\": quoted += "\\\(character)"
            default: quoted.append(character)
            }
        }
        var text = "{\"\(quoted)\"}"
        if let field { text += ".'" + field.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'" }
        return FormulaText(text, names: [name: note], order: .labelsFirst)
    }
}

extension CanvasEditor {
    /// The use a formula is, where what it names is a note or a frame, or is gone; nil for any other formula, one naming a file too.
    func noteUse(_ formula: FormulaText?) -> NoteUse? {
        guard let use = formula.flatMap(NoteUse.init) else { return nil }
        return file.record(use.note).map(isNamable) == false ? nil : use
    }

    /// Whether a shape is one `{{name}}` can stand for: a note, or a frame of them.
    func isNamable(_ record: AnyShapeRecord) -> Bool {
        !record.isOpaque && (registry.isTextCard(record.kind) || record.kind != Skill.kind && registry.isContainer(record))
    }

    /// The note or frame a card is, or stands for as a reference does; nil for any other.
    func noteShown(by record: AnyShapeRecord) -> AnyShapeRecord? {
        let shown = registry.standIns.directTarget(of: record).flatMap(file.record) ?? record
        return isNamable(shown) ? shown : nil
    }

    /// A note's name: its title, or else its first line. A frame goes by its title alone.
    func noteName(_ record: AnyShapeRecord) -> String? {
        if let title = TitleProperty.folded(record[TitleProperty.self]) { return title }
        guard let words = registry.words(of: record) else { return nil }
        let first = words.plainText { [registry, file] address in file.record(address.shape).flatMap { registry.title(of: $0) } }
            .split(whereSeparator: \.isNewline).lazy.compactMap { TitleProperty.folded(String($0)) }.first
        return first.map { String($0.prefix(NamedNote.longest)) }
    }

    /// A note's name in a sentence: a first line that stands for one in quotes.
    func saidName(_ record: AnyShapeRecord) -> String? {
        noteName(record).map { NamedNote.said($0, isTitle: TitleProperty.folded(record[TitleProperty.self]) != nil) }
    }

    /// A note's words where its name is said beside them: without the first line of one that goes by it, which would say it twice.
    func wordsBesideName(of record: AnyShapeRecord) -> String {
        guard case .success(let said) = cardWords(of: record.id) else { return "" }
        let words = said.typed.isEmpty ? said.text : said.typed
        guard TitleProperty.folded(record[TitleProperty.self]) == nil else { return words }
        let rest = words.drop(while: \.isWhitespace), line = rest.prefix { !$0.isNewline }
        // Of a line too long to be all name, what's past it.
        return String(rest.dropFirst(min(line.count, NamedNote.longest)))
    }

    /// Every note and frame a page can name, nearest first, a reference to one counted where the reference is.
    func namedNotes(from page: ShapeID) -> [NamedNote] {
        let file = file
        guard let home = file.board(containing: page) else { return [] }
        let skill = file.record(page)?.container, standIns = registry.standIns
        let boards = [home] + file.showableBoards(boardOwningKinds: registry.boardOwningKinds).filter { $0 != home }
        var found: [ShapeID: NamedNote] = [:], order = 0
        for board in boards {
            let shapes = file[board].shapes.sorted { a, b in
                let a = a.box ?? .zero, b = b.box ?? .zero
                return (a.minY, a.minX) < (b.minY, b.minX)
            }
            for record in shapes where !record.isOpaque {
                let stoodFor = standIns.directTarget(of: record)
                guard let note = stoodFor == nil ? record : stoodFor.flatMap(file.record), isNamable(note), let name = noteName(note) else { continue }
                let nearness = board != home ? 2 : skill.map { isHeld(record, in: $0, of: file) } == true ? 0 : 1
                order += 1
                if let was = found[note.id], was.nearness <= nearness { continue }
                let own = file.board(containing: note.id)
                found[note.id] = NamedNote(id: note.id, name: name, nearness: nearness, board: own == home ? nil : own, order: order)
            }
        }
        return found.values.sorted { ($0.nearness, $0.order) < ($1.nearness, $1.order) }
    }

    /// What the card a board is opened from is titled, which is what the board goes by.
    func boardName(_ board: BoardID) -> String {
        owner(of: board).flatMap { registry.title(of: $0) } ?? "Untitled"
    }

    /// A shape where the board shown has it: itself, or the card the board it's on is opened from.
    func onBoard(_ shape: ShapeID) -> ShapeID? {
        var next = shape, seen: Set<ShapeID> = []
        while document[next] == nil {
            guard seen.insert(next).inserted, let board = file.board(containing: next), let owner = owner(of: board) else { return nil }
            next = owner.id
        }
        return next
    }

    private func isHeld(_ record: AnyShapeRecord, in skill: ShapeID, of file: CanvasFile) -> Bool {
        var next = record.container, seen: Set<ShapeID> = []
        while let container = next, seen.insert(container).inserted {
            if container == skill { return true }
            next = file.record(container)?.container
        }
        return false
    }
}

// MARK: In a prompt

extension CanvasEditor {
    /// The notes a card in a prompt's row stands for, which is run once with each: a note, a reference's, or those of a frame that holds
    /// nothing else; nil for any other card.
    func rowNotes(_ card: ShapeID) -> [ShapeID]? {
        // A reference counts as its note only while it stands for it: one that may not, or that's still looking, is no note yet.
        let standing = standing(of: card)
        if let standing, standing.stood.count != 1 || topology?.directPart(of: card) != nil { return nil }
        guard let shown = file.record(standing?.stood[0] ?? card), isNamable(shown) else { return nil }
        guard !registry.isTextCard(shown.kind) else { return [shown.id] }
        guard let board = file.board(containing: shown.id) else { return nil }
        let held = file[board].contents(of: shown.id, containingKinds: registry.containingKinds).compactMap { file[board][$0] }
            .filter { registry.connectionEnds(of: $0) == nil }
            .sorted { ($0.box?.minY ?? 0, $0.box?.minX ?? 0) < ($1.box?.minY ?? 0, $1.box?.minX ?? 0) }
        let notes = held.compactMap(noteShown).filter { registry.isTextCard($0.kind) }
        return notes.count == held.count && !notes.isEmpty ? notes.map(\.id) : nil
    }

    /// A note's words as a prompt says them, without its title; nil for none.
    func noteSaid(_ note: ShapeID) -> String? {
        guard case .success(let words) = cardWords(of: note), !words.text.allSatisfy(\.isWhitespace) else { return nil }
        return words.text
    }

    /// The words that show where a blank holds one note.
    func noted(_ card: ShapeID) -> String? { rowNotes(card).flatMap { $0.count == 1 ? noteSaid($0[0]) : nil } }

    /// What a card put in a prompt is called on it: its headline where it has one, else its name. A reference is called as its original is;
    /// one for a row by the row, and one with no original, or several, by what it calls them.
    func promptName(of value: PromptValue) -> String {
        var original = value.card, called: String?
        if let standing = standing(of: value.card) {
            called = file.record(value.card).flatMap(registry.standIns.calls)
            if topology?.directPart(of: value.card) != nil {
                if case .success(let words) = cardWords(of: value.card) { called = words.text }
            } else if let one = standing.named ?? (standing.stood.count == 1 ? standing.stood[0] : nil) {
                original = one
            }
        }
        let name = mentions?.resolve(original).appearance?.promptName ?? called ?? value.label
        // One answer of a prompt is told from its latest by which turn it answered.
        guard let turn = value.turn, let card = file.record(value.card)?.typed(as: PromptCard.self)?.props,
              let place = card.turns.firstIndex(where: { $0.id == turn }) ?? card.before.flatMap({ before in before.turns.firstIndex { $0.id == turn }.map { before.parting(among: card.turns.count) + $0 } }) else {
            return name
        }
        return "\(name) · answer \(place + 1)"
    }

    /// Words asked, as a turn shows them: each blank that holds one note says its words, and any other one card its pill.
    func said(_ asking: some PromptAsking, filled: [String: PromptValue] = [:]) -> MentionText {
        asking.said(filled: filled) { noted($0) }
    }

    /// The note `{{name}}` means in a prompt's words; nil for none, and for two as near.
    func promptNote(called name: String, from prompt: ShapeID) -> NamedNote? {
        let same = namedNotes(from: prompt).filter { rowNotes($0.id) != nil }.called(name)
        return same.count == 1 ? same[0] : nil
    }
}

extension MentionAppearance {
    /// What a prompt calls it, in its words' pills (`PromptFront.style`) and everywhere else on its card: its headline where it has one of its
    /// own, else its name.
    var promptName: String { name(by: .headline) }
}

extension NamedNote {
    /// A note's words where a blank at `range` of `text` was: as they're written on a line of their own, else run together.
    static func standing(_ words: String, at range: Range<Int>, in text: NSString) -> String {
        let line = text.lineRange(for: NSRange(range))
        let around = text.substring(with: NSRange(line.location..<range.lowerBound)) + text.substring(with: NSRange(range.upperBound..<NSMaxRange(line)))
        return around.allSatisfy(\.isWhitespace) ? words.trimmingCharacters(in: .whitespacesAndNewlines) : run(words)
    }

    /// A name in a sentence, short enough for one; a first line that's taken for a name reads as words, so it's quoted.
    static func said(_ name: String, isTitle: Bool) -> String {
        let short = name.count > 30 ? name.prefix(29) + "…" : name
        return isTitle ? short : "“\(short)”"
    }

    /// What a name is looked up by, and two are the same by: as a title reads, a run of spaces one, and capitals aside.
    static func key(_ name: String) -> String { TitleProperty.folded(name)?.lowercased() ?? "" }

    /// A name as it can stand between braces.
    static func blank(_ name: String) -> String { String(name.filter { $0 != "{" && $0 != "}" && !$0.isNewline }).trimmingCharacters(in: .whitespaces) }

    /// Words of several lines as one.
    static func run(_ words: String) -> String {
        words.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension Array where Element == NamedNote {
    /// Those `name` means: the nearest of that name, several where they're equally near, none for no such name.
    func called(_ name: String) -> [NamedNote] {
        guard let name = TitleProperty.folded(name) else { return [] }
        let same = filter { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
        return same.filter { $0.nearness == same.first?.nearness }
    }
}

extension CanvasEditor {
    /// The note a page's pull takes its words from, and whether the pull's lines can be written back to it: it's a note, not a frame,
    /// that can be changed, and the page says its own words, no field of it and with no line left out. Nil for any other formula.
    func noteBehind(_ pull: String, on page: ShapeID) -> (note: ShapeID, isWritable: Bool)? {
        guard let formula = file.record(page)?[FormulasProperty.self]?[PullMarker.slot(pull)]?.formula, let use = NoteUse(formula),
              let note = file.record(use.note).flatMap(noteShown) else { return nil }
        let isWritable = use.field == nil && registry.isTextCard(note.kind) && !isReadOnly(inFile: note.id) && isSaidWhole(note, by: pull, on: page)
        return (note.id, isWritable)
    }

    /// Whether a page's folder has a note's words as the note has them, so what's written over them there may be written on the note: every
    /// line of them, none left out, and nothing in them that's more than typed (a mention, a value shown for words).
    private func isSaidWhole(_ note: AnyShapeRecord, by pull: String, on page: ShapeID) -> Bool {
        guard case .success(let words) = cardWords(of: note.id), registry.words(of: note)?.mentioned.isEmpty != false,
              !words.typed.isEmpty || words.text.isEmpty, let text = file.record(page)?.typed(as: SkillFile.self)?.props.text else { return false }
        let written = CommandGuard.write(text) { [promptBoard] in promptBoard?.answer(to: $0.id, on: page)?.lines.map(\.text) ?? [] }
        guard !written.leftOut.contains(where: { $0.pull == pull }) else { return false }
        let said = promptBoard?.answer(to: pull, on: page)?.lines.map(\.text).joined(separator: "\n") ?? ""
        return said == String(words.typed.reversed().drop(while: \.isNewline).reversed())
    }
}

extension Transaction {
    /// What a note is called in a blank it was let go on: one with no title is given the blank's name; nil where it has none.
    mutating func name(_ note: AnyShapeRecord, by blank: String, in editor: CanvasEditor) -> String? {
        guard TitleProperty.folded(note[TitleProperty.self]) == nil, editor.registry.isTextCard(note.kind), !editor.isReadOnly(inFile: note.id), !blank.contains("."),
              let name = TitleProperty.folded(blank) else { return editor.noteName(note) }
        update(inFile: note.id) { $0[TitleProperty.self] = name }
        return name
    }
}
