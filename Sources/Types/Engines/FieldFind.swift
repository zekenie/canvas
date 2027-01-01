import Canvas
import CanvasRPC
import CoreGraphics
import Find
import Foundation

// A shape's values as text, for Find and for what says the first of them (the issue list's row), and where a note's stand. What Find is
// given of them, on every kind, is `FieldFindPlugin`'s.

extension RowBook {
    /// What a shape shows of its values, as text for Find, and for the first value of its row in the issue list: a text for each value it has,
    /// named by the value's key, in the order the shape has them. Read from the record and the resolved fields alone, never from
    /// what is kept as shown, which the commit being heard may not have let go of. None for a type's own note.
    func findTexts(of record: AnyShapeRecord) -> [FindableText] {
        guard record[TypeSchemaProperty.self] == nil else { return [] }
        return kinds.contains(record.kind) ? rowTexts(of: record) : lineTexts(of: record)
    }

    /// A note's: the values its rows show, a folded one's too.
    private func rowTexts(of record: AnyShapeRecord) -> [FindableText] {
        guard let subject = subject(of: record), !subject.isType, let book = editor?.fieldBook else { return [] }
        let shown = book.shown(of: record), values = shown.values
        guard !values.isEmpty else { return [] }
        var fields: [Resolved.Field] = []
        for item in template(subject).items {
            switch item {
            case .field(let field): fields.append(field.resolved)
            case .fold(let fold): fields.append(contentsOf: fold.folded)
            // A relation row's pills are not searched: each name is found on its own note.
            case .relation: break
            }
        }
        return FieldFind.texts(of: values, fields: fields, in: book, types: editor?.types, workedOut: shown.workedOut)
    }

    /// A frame's, a subboard's or an arrow's: its types' fields, in the chain's order, then its own.
    private func lineTexts(of record: AnyShapeRecord) -> [FindableText] {
        guard let book = editor?.fieldBook else { return [] }
        let shown = book.shown(of: record), values = shown.values
        guard !values.isEmpty else { return [] }
        return FieldFind.texts(of: values, fields: book.all(of: record), in: book, types: editor?.types, workedOut: shown.workedOut)
    }

    /// Where a hit in one of a note's values is marked, world units: its row's value as it hugs it, or the fold's words when the
    /// field is folded. Nil for a field no row of the note carries.
    func findRowRect(of record: AnyShapeRecord, field key: String) -> CGRect? {
        guard let subject = subject(of: record), !subject.isType, let block = rowsRect(of: record) else { return nil }
        let template = template(subject)
        let place = template.items.firstIndex { item in
            switch item {
            case .field(let field): field.path.field == key
            case .fold(let fold): fold.folded.contains { $0.field.name == key }
            case .relation: false
            }
        }
        guard let place else { return nil }
        let shown = shownRows(of: record, subject: subject, template: template, block: block)
        guard shown.rows.indices.contains(place) else { return nil }
        return focusRect(of: shown.rows[place], class: nil).offsetBy(dx: block.minX, dy: block.minY)
    }
}

@MainActor
enum FieldFind {
    /// A text for each of these fields that holds a value, named by its key, as its row or line shows it. A field whose type is gone
    /// shows its dashed chip and no text.
    ///
    /// A number is found as its row writes it and as its digits: where its field's numbers have separators, `28,649` and `28649`; a
    /// worked-out one as the answer says it (two decimals at most) and as it is kept.
    static func texts(of values: FieldValues, fields: [Resolved.Field], in book: FieldBook, types: TypeIndex?,
                      workedOut: Set<String>) -> [FindableText] {
        var texts: [FindableText] = []
        for field in fields {
            // A mention is found by the name its shape has now, as the row shows it.
            guard let held = values[field.field.name].flatMap(FieldValues.pruned).map(book.live) else { continue }
            switch book.kind(of: field) {
            case .typeFields(let target), .listOfTypeFields(let target):
                if types?.isType(target) != true { continue }
            default: break
            }
            var shown = lines(of: held, field: field, in: book)
            var kept: String?
            if case .plain(.number(_)) = book.kind(of: field), case .number(let number) = held {
                let grouped = book.editor?.fieldNumbers?.isGrouped(field) == true
                let written = workedOut.contains(field.field.name) ? FieldNumbers.text(ofAnswer: number, grouped: grouped) : FieldNumbers.text(of: number, grouped: grouped)
                shown = [written]
                if written != FieldText.shortest(number) { kept = FieldText.shortest(number) }
            }
            if !shown.isEmpty { texts.append(FindableText(field: field.field.name, text: shown.joined(separator: "\n"))) }
            // The digits as they are kept are a text of their own, so what says the first text (the issue list's row) says it once.
            if let kept { texts.append(FindableText(field: field.field.name, text: kept)) }
        }
        return texts
    }

    /// Every text a value holds as its field shows it, one a line: a plain value as its row says it, a list's
    /// elements, a group's filled members (a member with more in it by its own texts, to any depth), a list of
    /// groups' elements' members, pairs' names and values, an either by whichever branch the value is, what
    /// no control suits by its strings. A yes or no gives none.
    static func lines(of value: JSONValue, field: Resolved.Field, in book: FieldBook) -> [String] {
        switch book.kind(of: field) {
        case .plain(let kind):
            return shown(value, as: kind)
        case .choices(let options):
            return elements(of: value).flatMap { shown($0, as: .choice(options)) }
        case .list(let kind):
            return elements(of: value).flatMap { shown($0, as: kind) }
        case .group, .typeFields:
            return members(of: value, field: field, in: book)
        case .listOfGroups, .listOfTypeFields:
            guard let item = book.item(of: field) else { return leaves(of: value) }
            return elements(of: value).flatMap { lines(of: $0, field: item, in: book) }
        case .pairs(let kind):
            guard let pairs = value.objectValue else { return leaves(of: value) }
            return pairs.keys.sorted().flatMap { key in [key] + (pairs[key].map { shown($0, as: kind) } ?? []) }
        case .either(let first, let second):
            if case .plain(let a) = first, case .plain(let b) = second {
                return a == .yesNo && b == .yesNo ? [] : [FieldText.shown(value, asOneOf: [a, b])]
            }
            let branches = book.branches(of: field)
            for branch in branches where FieldSummary.fits(value, book.kind(of: branch)) {
                return lines(of: value, field: branch, in: book)
            }
            return leaves(of: value)
        case .other:
            return strings(of: value)
        }
    }

    private static func shown(_ value: JSONValue, as kind: PlainKind) -> [String] {
        kind == .yesNo ? [] : [FieldText.shown(value, as: kind)]
    }

    private static func elements(of value: JSONValue) -> [JSONValue] {
        value.arrayValue ?? [value]
    }

    /// A group's, or another type's, filled members in the members' order. A type that is gone has none to
    /// say which is which: the stored object's strings and numbers.
    private static func members(of value: JSONValue, field: Resolved.Field, in book: FieldBook) -> [String] {
        guard let held = value.objectValue else { return leaves(of: value) }
        let fields = book.members(of: field)
        if fields.isEmpty { return leaves(of: value) }
        return fields.flatMap { member -> [String] in
            guard let inner = held[member.field.name].flatMap(FieldValues.pruned) else { return [] }
            return lines(of: inner, field: member, in: book)
        }
    }

    /// The strings and the numbers a value holds, in key order.
    private static func leaves(of value: JSONValue) -> [String] {
        switch value {
        case .string(let text): [text]
        case .number(let number): [FieldText.shortest(number)]
        case .object(let members): members.keys.sorted().flatMap { leaves(of: members[$0] ?? .null) }
        case .array(let elements): elements.flatMap(leaves)
        case .bool, .null: []
        }
    }

    private static func strings(of value: JSONValue) -> [String] {
        switch value {
        case .string(let text): [text]
        case .object(let members): members.keys.sorted().flatMap { strings(of: members[$0] ?? .null) }
        case .array(let elements): elements.flatMap(strings)
        case .number, .bool, .null: []
        }
    }
}
