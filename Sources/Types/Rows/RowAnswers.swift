import AppKit
import Canvas
import CanvasRPC
import CoreGraphics
import Formulas
import Selection
import Titles

// What a note's rows say of formulas. On a type's note, a field a formula fills says the formula (`FormulaRows`). On a note of the
// type, it says the answer where the value would stand: a quiet `=`, then the value as a typed one of its field reads (a day
// `Mar 3, 2026`, a choice by its label, yes or no as the box, a number as the field writes its numbers); an answer that is nothing
// says why, quietly; trouble has no `=` and says in a few words what is wrong, in the red of a wrong value, or faint where it
// only waits for something that is. Nothing shows until the first answer has come. A value typed where a formula gives one shows
// as typed. Every value stands somewhere (`places`), so whoever lights what an answer read finds it; one that is lit is drawn in
// its look, the box and the ink over it (`FormulaMarkLook`).

/// Where a formula of a type's note is wrong, as a place in its words.
struct SlipKey: Hashable {
    let type: ShapeID
    let slot: String
    let text: String
    let isDraft: Bool
}

struct SlipRange {
    let range: Range<Int>?
}

extension RowBook {
    // MARK: What the board says

    /// Answers landed. A note whose values moved is shown again, and only such a note; a slip landing or mended in a type's formula
    /// redraws the type's note. What is lit moves with the answer a look is worked out for, not here.
    func answersDidLand(_ change: FormulaAnswersChange) {
        guard let editor else { return }
        var moved = false, slipped = false
        let counted = countsDidChange(change)
        for (id, slots) in change.slots {
            if editor.types?.isType(id) == true {
                slipped = true
                continue
            }
            guard slots.contains(where: { !$0.hasPrefix("$") }) else { continue }
            shown[id] = nil
            moved = true
        }
        if slipped { slips = [:] }
        guard moved || slipped || !counted.isEmpty else { return }
        editor.setNeedsDisplay()
        if moved {
            // A value changed its width, so where it stands.
            editor.shapeSpotsDidChange()
            rowsChanged()
        }
    }

    /// How many shapes say something of their own over a type's formula changed for the types whose shapes' answers landed: their notes
    /// say it afresh, and are laid out again, since the words are as long as they are. The types that say another count.
    private func countsDidChange(_ change: FormulaAnswersChange) -> Set<ShapeID> {
        guard !overs.isEmpty, let formulas = editor?.formulas else { return [] }
        return recount { key, kept in
            let landed = change.slots.filter { $0.value.contains(key.slot) }.keys
            return landed.isEmpty ? kept : kept.subtracting(landed).union(formulas.shapes(landed, over: key.type, key.slot))
        }
    }

    /// Shapes went, and what they said over a type's formula with them: nothing lands for a shape that is gone.
    func letGoOfCounts(of shapes: Set<ShapeID>) {
        guard !overs.isEmpty, let editor else { return }
        let gone = shapes.filter { editor.shape(inFile: $0) == nil }
        if !gone.isEmpty { _ = recount { _, kept in kept.isDisjoint(with: gone) ? kept : kept.subtracting(gone) } }
    }

    private func recount(_ counted: (OverKey, Set<ShapeID>) -> Set<ShapeID>) -> Set<ShapeID> {
        var types: Set<ShapeID> = []
        for (key, kept) in overs {
            let now = counted(key, kept)
            guard now != kept else { continue }
            overs[key] = now
            if now.count != kept.count { types.insert(key.type) }
        }
        for type in types { templates[RowSubject(list: [type], isType: true)] = nil }
        if !types.isEmpty {
            editor?.shapesDidChangeLayout(types)
            rowsChanged()
        }
        return types
    }

    /// The numbers of these shapes' fields are written the other way now: their rows are made again.
    func numbersDidChange(for ids: Set<ShapeID>) {
        for id in ids { shown[id] = nil }
        editor?.setNeedsDisplay()
        editor?.shapeSpotsDidChange()
        rowsChanged()
    }

    // MARK: The words of an answer

    /// What a note says where a formula fills a field and nothing is typed: the answer as it has landed (none yet: `.coming`).
    func worked(_ answer: FormulaAnswer?, for field: FieldRowTemplate) -> Worked {
        Worked.of(answer, kind: field.kind, grouped: editor?.fieldNumbers?.isGrouped(field.resolved) == true) { [weak editor] id in
            editor?.shape(inFile: id).flatMap { editor?.registry.title(of: $0) }
        }
    }

    // MARK: Where a formula of a type is wrong

    /// Where the words of a type's formula are wrong, in characters: a slip of its own (the engine says which, in the words as they
    /// stand), or what a draft left half written lacks. Nil for none. Kept by what it was asked of, until a slip lands or is mended.
    func wrongRange(of field: FieldRowTemplate, on type: ShapeID) -> Range<Int>? {
        guard let words = field.formula, let formulas = editor?.formulas else { return nil }
        let key = SlipKey(type: type, slot: field.slot, text: words.text, isDraft: field.isDraft)
        if let kept = slips[key] { return kept.range }
        let names = FormulaNamesKey([type]), range: Range<Int>?
        if field.isDraft {
            range = formulas.problem(with: FormulaText(words.text, order: .labelsFirst), for: names).map { $0.range ?? 0..<words.text.count }
        } else {
            range = formulas.slip(ofGiver: field.giver, field.slot, for: names).map { $0.range ?? 0..<words.text.count }
        }
        if slips.count >= Self.shownCapacity { slips = [:] }
        slips[key] = SlipRange(range: range)
        return range
    }

    /// The slip of a type's formula, for VoiceOver: what is wrong, as a face says it; nil where nothing is.
    func slip(of field: FieldRowTemplate, on type: ShapeID) -> String? {
        guard let formulas = editor?.formulas, field.formula != nil else { return nil }
        let names = FormulaNamesKey([type])
        if field.isDraft, let words = field.formula {
            return formulas.problem(with: FormulaText(words.text, order: .labelsFirst), for: names)?.line
        }
        return formulas.slip(ofGiver: field.giver, field.slot, for: names)?.line
    }

    /// A type's formula row, drawn: the formula beside the name or under it, what is wrong with it marked.
    func drawFormula(of field: FieldRowTemplate, words: FormulaRowWords, on type: ShapeID, row: CGRect, value: CGRect, to cg: CGContext) {
        let layout = FormulaRows.layout(of: words, at: row.width)
        let face = FormulaRows.face(of: words.text, wrong: wrongRange(of: field, on: type), isDraft: field.isDraft, dots: words.dots)
        FormulaRows.draw(face, layout: layout, typedOver: words.typedOver, row: row, value: value, to: cg)
    }

    // MARK: Where an answer stands

    /// The width of what a worked-out value says on its line: the `=`, the gap, and the value.
    func width(of worked: Worked) -> CGFloat? {
        let eq = FieldLines.width(of: "=", .kind) + TypesStyle.answerGap
        switch worked {
        case .value(let text): return eq + FieldLines.width(of: text, .value)
        case .box: return eq + TypesStyle.boxSize
        case .nothing(let words): return eq + FieldLines.width(of: words, .kind)
        case .trouble(let short, _, _): return FieldLines.width(of: short, .value)
        case .coming: return nil
        }
    }

    /// How wide a row's value is as it is drawn, the `=` of an answer with it; nil for a row that holds none (a fold, a relation row,
    /// one with nothing in it, a type that is gone).
    func valueWidth(of row: ShownRow) -> CGFloat? {
        switch row.content {
        case .text(let text), .summary(let text): FieldLines.width(of: text, .value)
        case .mentioning(let mentions): mentions.width
        case .choice(let label?): FieldLines.width(of: label, .value)
        case .box: TypesStyle.boxSize
        case .worked(let worked): width(of: worked)
        case .draft(let text, let equals, _): draftWidth(text, equals: equals)
        default: nil
        }
    }

    /// The width of a formula left half written, its `=` too.
    func draftWidth(_ text: String, equals: Bool) -> CGFloat {
        equals ? FormulaRows.face(of: text, wrong: nil, isDraft: true).line.width : FieldLines.width(of: text, .value)
    }

    /// Where a row's value stands, from the block's top-left: its words with the place's room to each side, as tall as a lit value's
    /// box is in a row. Nil for a row that holds no value.
    func place(of row: ShownRow) -> CGRect? {
        guard let words = valueWidth(of: row) else { return nil }
        let outset = TypesStyle.placeOutset
        let width = min(row.valueRect.width, words)
        return CGRect(x: row.valueRect.minX - outset, y: row.rect.midY - TypesStyle.placeHeight / 2, width: width + 2 * outset, height: TypesStyle.placeHeight)
    }

    /// Where the answer a typed value stands over is struck out, from the block's top-left: its words, after the value and the gap, cut
    /// to what is left of the column; nil when there is too little left for it, or nothing stands over.
    func coveredPlace(of row: ShownRow) -> (words: CGRect, box: CGRect)? {
        guard let text = row.covered, let words = valueWidth(of: row) else { return nil }
        // The field a value is typed in is never narrower than its least.
        let value = row.isTypedIn ? max(words, TypesStyle.fieldFocusMinimum - 2 * TypesStyle.fieldFocusOutset) : words
        let start = row.valueRect.minX + min(row.valueRect.width, value) + TypesStyle.coveredGap
        let room = row.valueRect.maxX - start
        guard room >= TypesStyle.coveredLeast else { return nil }
        let width = min(room, FieldLines.width(of: text, .covered))
        let outset = TypesStyle.placeOutset
        return (CGRect(x: start, y: row.rect.minY, width: width, height: row.rect.height),
                CGRect(x: start - outset, y: row.rect.midY - TypesStyle.placeHeight / 2, width: width + 2 * outset, height: TypesStyle.placeHeight))
    }

    /// Where the name of a row stands, from the block's top-left: its words, with the place's room to each side.
    func namePlace(of row: ShownRow) -> CGRect {
        let width = min(row.nameRect.width, FieldLines.width(of: row.name, row.isUnnamed ? .needed : .muted))
        let outset = TypesStyle.placeOutset
        return CGRect(x: row.nameRect.minX - outset, y: row.rect.midY - TypesStyle.placeHeight / 2, width: width + 2 * outset, height: TypesStyle.placeHeight)
    }

    /// Where the values of a shape stand on the board: a note's, each row that holds one, typed ones too (a formula reads them), the
    /// name of each it has of its own and the answer it stands over, struck out; where the next goes; a type's, the formula each of its rows
    /// says and how many say something over it, and each row as a whole.
    func places(of record: AnyShapeRecord) -> [FormulaPlace] {
        guard kinds.contains(record.kind) else { return [] }
        guard let subject = subject(of: record) else { return newPlaces(of: record, rows: nil) }
        if subject.isType {
            let formulas = rowsRect(of: record).map { formulaPlaces(of: record, subject: subject, in: $0).map(\.place) } ?? []
            // A row as a whole is a place only while a field is written, which may name it.
            return formulas + (editor?.formulaLight?.writing == nil ? [] : fieldPlaces(of: record, subject: subject)) + newPlaces(of: record, rows: nil)
        }
        guard let edited = editedRows(for: record) else { return [] }
        var places: [FormulaPlace] = []
        let origin = edited.block.origin
        for (index, row) in edited.shown.rows.enumerated() {
            guard let key = row.slot else { continue }
            if let rect = place(of: row) { places.append(FormulaPlace(key, rect.offsetBy(dx: origin.x, dy: origin.y))) }
            if edited.field(index)?.isOwn == true { places.append(FormulaPlace(key, namePlace(of: row).offsetBy(dx: origin.x, dy: origin.y), .name)) }
            if let box = coveredPlace(of: row)?.box { places.append(FormulaPlace(key, box.offsetBy(dx: origin.x, dy: origin.y), .covered)) }
        }
        return places + newPlaces(of: record, rows: edited.block)
    }

    /// A type's note: the words that say how many are typed over each formula its rows say, then the box round the formula, with the field.
    private func formulaPlaces(of record: AnyShapeRecord, subject: RowSubject, in block: CGRect) -> [(field: FieldRowTemplate, place: FormulaPlace)] {
        let template = template(subject)
        guard template.hasFormulas, spot(of: record, template: template, observing: false) == .rows else { return [] }
        let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
        return template.items.enumerated().flatMap { row, item -> [(field: FieldRowTemplate, place: FormulaPlace)] in
            guard case .field(let field) = item else { return [] }
            return formulaPlaces(of: field, row: row, geometry: geometry, on: record).map { (field, $0) }
        }
    }

    /// The rows of a type's note, each the whole of what it says of a field.
    private func fieldPlaces(of record: AnyShapeRecord, subject: RowSubject) -> [FormulaPlace] {
        let template = template(subject)
        guard let block = rowsRect(of: record), spot(of: record, template: template, observing: false) == .rows else { return [] }
        let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
        return template.items.enumerated().compactMap { row, item in
            guard case .field(let field) = item else { return nil }
            return FormulaPlace(field.slot, geometry.rect(row), .field)
        }
    }

    private func formulaPlaces(of field: FieldRowTemplate, row: Int, geometry: RowGeometry, on record: AnyShapeRecord) -> [FormulaPlace] {
        guard let words = field.formula else { return [] }
        let width = geometry.block.width, layout = FormulaRows.layout(of: words, at: width)
        let lines = FormulaRows.face(of: words.text, wrong: wrongRange(of: field, on: record.id), isDraft: field.isDraft, dots: words.dots).lines(of: layout, at: width)
        let count = FormulaRows.countPlace(of: layout, lines: lines, row: geometry.rect(row), value: geometry.valueRect(row))
        let rect = FormulaRows.place(of: layout, name: words.name, row: geometry.rect(row), value: geometry.valueRect(row), lines: lines)
        return (count.map { [FormulaPlace(field.slot, $0, .overs, wordsSize: TypesStyle.overFontSize)] } ?? []) + [FormulaPlace(field.slot, rect, .formula)]
    }

    /// The same as stops of the keyboard, each with what it is called, from the block's top-left.
    func formulaStops(of record: AnyShapeRecord, subject: RowSubject, in block: CGRect) -> [FormulaStop] {
        formulaPlaces(of: record, subject: subject, in: block).compactMap { field, place in
            guard let title = place.content == .overs ? spokenCount(of: field) : spoken(field, on: record.id) else { return nil }
            return FormulaStop(cell: FormulaCell(record.id, place.slot, place.content), rect: place.rect.offsetBy(dx: -block.minX, dy: -block.minY), title: title)
        }
    }

    // MARK: Where the next value goes

    /// Whether a shape holds values at all, so that the next may be given it: a kind that draws rows, and not a relationship type,
    /// which is a pill.
    private func holdsValues(_ record: AnyShapeRecord) -> Bool {
        kinds.contains(record.kind) && record[RelationshipProperty.self] != true
    }

    /// The row where the next value of a shape goes, 22 high, in the rows' width: under the last row (as high as the paper under it lets
    /// it be, never over what the row says), or where the first would stand under the words, as a row's own line; and the hairline that opens a
    /// first row under words, when it fits in the paper. Nothing for a shape that can't change, and without a place to put it: a kind
    /// that says where its rows would start with none.
    func newLine(of record: AnyShapeRecord, rows: CGRect?) -> (line: CGRect, rule: CGRect?)? {
        guard holdsValues(record), let editor, !editor.isReadOnly(inFile: record.id) else { return nil }
        let height = TypesStyle.rowHeight, margin = TypesStyle.newLineMargin
        if let rows {
            guard let paper = editor.shapeContext.frame(of: record) else { return nil }
            let center = min(rows.maxY + height / 2, paper.maxY - margin), half = min(height / 2, max(TypesStyle.newLineReach, center - rows.maxY))
            return (CGRect(x: rows.minX, y: center - half, width: rows.width, height: 2 * half), nil)
        }
        guard let bare = editor.registry.typeRows(of: record.kind)?.bare(record, editor.shapeContext, isEdited(record)) else { return nil }
        let lead = hasLead(record), top = bare.block.minY + (lead ? TypesStyle.rowsLead : 0)
        let center = min(top + height / 2, bare.paper.maxY - margin)
        let fits = center == top + height / 2
        let line = CGRect(x: bare.block.minX, y: center - height / 2, width: bare.block.width, height: height)
        return (line, lead && fits ? CGRect(x: bare.block.minX, y: bare.block.minY, width: bare.block.width, height: 1) : nil)
    }

    private func newPlaces(of record: AnyShapeRecord, rows: CGRect?) -> [FormulaPlace] {
        guard let place = newLine(of: record, rows: rows ?? rowsRect(of: record)) else { return [] }
        return [FormulaPlace("", place.line.insetBy(dx: -TypesStyle.placeOutset, dy: 0), .new, rule: place.rule)]
    }

    // MARK: What it is to a person who can't see it

    /// What VoiceOver says of a worked-out value: `average order, 48.5, worked out`; a trouble says its whole message in the value's
    /// place.
    func spoken(_ worked: Worked, named name: String) -> String? {
        worked.spoken.map { "\(name), \($0)" + (isTrouble(worked) ? "" : ", \(TypesStyle.workedOut)") }
    }

    /// What VoiceOver says of a value that stands as an answer: what a formula came to, or one left half written.
    func spoken(_ row: ShownRow) -> String? {
        if let worked = row.worked { return spoken(worked, named: row.name) }
        if case .draft(let text, let equals, _) = row.content { return "\(row.name), \(TypesStyle.draft)" + (equals ? ": \(text)" : ", \(text)") }
        return nil
    }

    /// What VoiceOver says of a type's formula row: `average order, worked out: avg(orders.total)`, and what is wrong with it.
    func spoken(_ field: FieldRowTemplate, on type: ShapeID) -> String? {
        guard let words = field.formula else { return nil }
        let said = field.isDraft ? "\(field.name), \(TypesStyle.draft): \(words.text)" : "\(field.name), \(TypesStyle.workedOut): \(words.text)"
        return slip(of: field, on: type).map { "\(said), \($0)" } ?? said
    }

    /// What VoiceOver says of how many shapes say something over a type's formula: `average order, 2 typed over`.
    private func spokenCount(of field: FieldRowTemplate) -> String? {
        field.formula.map { "\(field.name), \(FieldWords.typedOver($0.typedOver))" }
    }

    private func isTrouble(_ worked: Worked) -> Bool {
        if case .trouble = worked { true } else { false }
    }
}

extension TypesStyle {
    /// What VoiceOver says of one left half written.
    static let draft = FieldWords.draft
    /// What VoiceOver calls the pill that says a value's formula, before the value's name.
    static let formulaOf = "Formula of "
    /// What VoiceOver calls the name of a value of a shape's own: what a press on it does.
    static let giveName = "Name the Value"
    static func rename(_ name: String) -> String { "Rename \(name)" }
}
