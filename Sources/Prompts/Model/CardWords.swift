import Canvas
import CanvasRPC
import CoreGraphics
import Foundation
import Find
import Mentions
import Titles
import Topology
import Types

/// What a card says to a model or a page: its whole words, and what it's called apart from them. A text card's are as they're typed, with its
/// values under them, a line each (`liked: yes`); a file's are its text, what its pulls came to in it; a frame's are each shape's in it; a prompt's
/// are its latest answer; a reference's are those of what it stands for; anything else's are the texts it shows.
public struct CardWords: Sendable, Equatable {
    /// Why a card has no words to give.
    public enum Refusal: Error, Sendable, Hashable {
        /// It isn't in the file.
        case gone
        /// A picture, or another file that isn't text, or one too large for the board to hold; a reference that stands for nothing.
        case notText
        /// A prompt with no answer yet.
        case noAnswer
    }

    /// Empty for one with no name of its own: a note called by its first line has it in its words.
    public let title: String
    public let text: String
    /// The same without its values.
    let typed: String

    public init(title: String = "", text: String) { self.init(title: title, typed: text, values: "") }

    init(title: String, typed: String, values: String) {
        self.title = title
        self.typed = typed
        text = [typed, values].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    public var isEmpty: Bool { title.isEmpty && text.isEmpty }
    /// Nothing but white space.
    var isBlank: Bool { title.isEmpty && text.allSatisfy(\.isWhitespace) }

    /// Its words under its title, as a heading; the words alone where their first line is the title already.
    public var titled: String { under("## \(title)\n", text) }

    /// As a page pulls it in, several in a row: its words right under its title. A value is pulled by its own name, so they're here only for a
    /// card that says nothing else.
    var pulled: String { under("### \(title)", typed.isEmpty ? text : typed) }

    private func under(_ heading: String, _ words: String) -> String {
        let first = words.prefix { !$0.isNewline }.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        if title.isEmpty || first == title { return words }
        return words.isEmpty ? title : "\(heading)\n\(words)"
    }
}

/// A card as a prompt takes its words: of a prompt's, maybe one of its answers.
struct CardAnswer: Hashable {
    let card: ShapeID
    var turn: PartID?
    var run: Int?
}

extension PromptValue {
    var answer: CardAnswer { CardAnswer(card: card, turn: turn, run: run) }
}

extension CanvasEditor {
    /// The words of a card on any board of the file, as it is now.
    public func cardWords(of card: ShapeID) -> Result<CardWords, CardWords.Refusal> {
        let file = file
        guard let record = file.record(card), !record.isOpaque else { return .failure(.gone) }
        return cardWords(of: record, in: file, through: [])
    }

    /// The words of a card put in a prompt: one that says nothing at all is refused, as one with no words is, so a run never goes out
    /// with a gap where it was. A skill still takes such a note, to be typed in.
    func sentWords(of card: ShapeID) -> Result<CardWords, CardWords.Refusal> {
        let found = cardWords(of: card)
        if case .success(let words) = found, words.isBlank { return .failure(.notText) }
        return found
    }

    /// The words of what's in a prompt's row or words: the card's, or the one answer of a prompt that was put there.
    func sentWords(of value: PromptValue) -> Result<CardWords, CardWords.Refusal> {
        guard let turn = value.turn else { return sentWords(of: value.card) }
        guard let record = file.record(value.card), let card = record.typed(as: PromptCard.self)?.props else { return .failure(.gone) }
        guard let turn = card.everyTurn.first(where: { $0.id == turn }) else { return .failure(.noAnswer) }
        let answers = file.answers(to: turn)
        let picked = value.run.flatMap { answers.indices.contains($0) && !answers[$0].text.isEmpty ? answers[$0] : nil }
        guard let answer = picked ?? answers.first(where: { $0.outcome == .finished && !$0.text.isEmpty }) ?? answers.first(where: { !$0.text.isEmpty }) else {
            return .failure(.noAnswer)
        }
        return .success(CardWords(title: registry.title(of: record) ?? "", text: answer.text))
    }

    /// What a card that stands for others (a reference pill) names, and what it stands for now; nil for any other card.
    func standing(of card: ShapeID) -> (named: ShapeID?, stood: [ShapeID])? {
        guard let topology, topology.standInKind(of: card) != nil else { return nil }
        return (topology.directTarget(of: card), topology.forwards(of: card))
    }

    /// Whether each reference stands for what it did when it was read.
    func standsAsRead(_ stood: [ShapeID: [ShapeID]]) -> Bool {
        stood.allSatisfy { standing(of: $0.key)?.stood == $0.value }
    }

    /// `through` holds the frames and references being read, so one that leads back to itself says nothing the second time.
    private func cardWords(of record: AnyShapeRecord, in file: CanvasFile, through: Set<ShapeID>) -> Result<CardWords, CardWords.Refusal> {
        guard !through.contains(record.id) else { return .failure(.notText) }
        let through = through.union([record.id])
        if let standing = standing(of: record.id) {
            return standInWords(standing, at: topology?.directPart(of: record.id), in: file, through: through)
        }
        let title = registry.title(of: record) ?? ""
        func words(_ text: String) -> Result<CardWords, CardWords.Refusal> { .success(CardWords(title: title, text: text)) }
        if let page = record.typed(as: SkillFile.self) {
            guard let asset = page.props.asset else {
                return words(PulledLines(file[PulledLinesProperty.self]).writtenOut(page.props.text, of: record.id))
            }
            guard let text = asset.data.flatMap({ $0.contains(0) ? nil : String(everyByteOf: $0) }) else { return .failure(.notText) }
            return words(text)
        }
        if record.kind == PromptCard.kind {
            guard let answer = file.latestAnswer(of: record.id) else { return .failure(.noAnswer) }
            return words(answer.text)
        }
        if let text = registry.words(of: record) {
            let said = text.plainText { [registry] address in file.record(address.shape).flatMap { registry.title(of: $0) } }
            let values = noteFields(record.id).map { "\($0.name): \($0.value)" }.joined(separator: "\n")
            return .success(CardWords(title: record[TitleProperty.self] ?? "", typed: said, values: values))
        }
        if registry.isContainer(record), let board = file.board(containing: record.id) {
            let held = file[board].contents(of: record.id, containingKinds: registry.containingKinds).compactMap { file[board][$0] }
            // A skill's files as its folder has them: `SKILL.md`, then down the board.
            let inOrder = SkillContents(of: record.id, on: file[board])?.files.compactMap { file[board][$0.id] } ?? held.sorted { a, b in
                guard let a = a.box, let b = b.box else { return b.box == nil && a.box != nil }
                return (a.minY, a.minX) < (b.minY, b.minX)
            }
            // What can't be said is left out here, where nothing else says it.
            return words(inOrder.compactMap { try? cardWords(of: $0, in: file, through: through).get().titled }.filter { !$0.isEmpty }.joined(separator: "\n\n"))
        }
        return words(shownTexts(of: record.id).filter { !$0.isName }.map(\.text).joined(separator: "\n"))
    }

    /// A reference's: those of what it stands for, as it would give them itself; of one row, the row's name; of several, each
    /// under its own. One whose shape is gone is gone, and one that stands for nothing (empty, not public, a query with no answer)
    /// has no words.
    private func standInWords(_ standing: (named: ShapeID?, stood: [ShapeID]), at row: PartID?, in file: CanvasFile,
                       through: Set<ShapeID>) -> Result<CardWords, CardWords.Refusal> {
        if let named = standing.named, file.record(named) == nil { return .failure(.gone) }
        let records = standing.stood.compactMap { file.record($0) }.filter { !$0.isOpaque }
        guard let first = records.first else { return .failure(.notText) }
        if let row {
            guard let part = registry.parts(of: first)?.first(where: { $0.id == row }) else { return .failure(.gone) }
            return .success(CardWords(text: part.name(in: registry.title(of: first) ?? "")))
        }
        if records.count == 1 { return cardWords(of: first, in: file, through: through) }
        let said = records.compactMap { try? cardWords(of: $0, in: file, through: through).get().titled }.filter { !$0.isEmpty }
        return said.isEmpty ? .failure(.notText) : .success(CardWords(text: said.joined(separator: "\n\n")))
    }

    /// Each value a card shows, typed or worked out, in its rows' order, named as its row is.
    func noteFields(_ id: ShapeID) -> [(name: String, value: String)] {
        guard let book = fieldBook, let record = file.record(id) else { return [] }
        let shown = book.shown(of: record).values, types = record[IsAProperty.self]?.map(\.shape) ?? []
        return book.all(of: record).compactMap { field -> (name: String, value: String)? in
            guard let value = shown[field.field.name] else { return nil }
            let summary = FieldSummary.of(value, field: field, in: book, types: types), text = switch summary {
            case .value(let text): text
            case .items(let items): items.joined(separator: ", ")
            case .count, .pair, .json: book.live(value).compactText
            case .empty: ""
            }
            return text.isEmpty ? nil : (FieldName.words(of: field.field), text)
        }
    }
}
