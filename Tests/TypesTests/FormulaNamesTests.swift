@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Mentions
import Queries
import TestKit
import Titles
import Topology
import Types
import Validation

// What a note answers to in a formula, by its types (`TypeFormulasPlugin`): its types' fields in the order of its rows, each with
// its label, its kind and the formula of the type whose definition it is; a row for each relationship row its notes get, with the
// arrows that declare it, the searches that find its arrows (which must find exactly the arrows the relationship index shows in
// it) and the names of what is at the other end. Made once for each list of types, and said to have changed when a type or a
// relationship changes with no commit to a note that has them.

@MainActor private func formulaNamesEditor(file: CanvasFile? = nil, more: [any CanvasPlugin] = []) throws -> CanvasEditor {
    try bondEditor(file: file, more: [QueriesPlugin(), TitleQueriesPlugin(), ValidationQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin()] + more)
}

@MainActor private func names(_ editor: CanvasEditor, _ types: [ShapeID]) throws -> FormulaNames {
    try require(editor.formulas?.names(for: FormulaNamesKey(types)))
}

/// A drag that holds an arrow.
private final class HeldArrow {
    let touching: Set<ShapeID>
    init(_ arrow: ShapeID) { touching = [arrow] }
}

extension HeldArrow: Session {
    func drag(_: Pointer, in _: CanvasEditor) {}
    func end(_: Pointer, in _: CanvasEditor) {}
}

@MainActor private func record(_ editor: CanvasEditor, _ id: ShapeID) throws -> AnyShapeRecord { try require(editor.document[id]) }

private func idText(_ id: ShapeID) -> String { id.rawValue.uuidString }

@MainActor private let formulaNamesCase1 = test("a note answers to the fields of its types in the order of its rows, each with its label, its kind, the type whose definition it is and that definition's formula") {
    let editor = try formulaNamesEditor()
    let person = editor.addType("""
    {"type": "object", "properties": {"name": {"type": "string"}, "birthDate": {"type": "string", "format": "date"}, "shipping_address": {"type": "object", "properties": {"city": {"type": "string"}}},
      "level": {"enum": ["gold", "silver"], "title": "Tier"}, "active": {"type": "boolean"}, "age": {"type": "integer", "x-canvas-formula": "year(today) - year(birthDate)"}, "tags": {"type": "array", "items": {"type": "string"}}}}
    """, title: "Person")
    let employee = editor.addType(#"{"properties": {"salary": {"type": "number", "x-canvas-formula": "base * 2"}, "name": {"type": "string", "title": "Full name"}}}"#, title: "Employee")
    editor.addTypeLink(person, to: employee)
    let shown = try names(editor, [employee])
    expectEqual(shown.title, "Employee")
    let keys: [String] = ["name", "birthDate", "shipping_address", "level", "active", "age", "tags", "salary"]
    expectEqual(shown.values.map { $0.key }, keys)
    let labels: [String] = ["Full name", "birth date", "shipping address", "Tier", "active", "age", "tags", "salary"]
    expectEqual(shown.values.map { $0.label }, labels)
    let kinds: [FormulaKind] = [.text, .day, .any, .choice([.text("gold"), .text("silver")]), .yesNo, .number, .any, .number]
    expectEqual(shown.values.map { $0.kind }, kinds)
    let givers: [ShapeID] = [employee, person, person, person, person, person, person, employee]
    expectEqual(shown.values.map { $0.giver }, givers, "the winner's, name restated by the Employee")
    let formulas: [String?] = [nil, nil, nil, nil, nil, "year(today) - year(birthDate)", nil, "base * 2"]
    expectEqual(shown.values.map { $0.formula?.text }, formulas)
    expect(shown.rows.isEmpty)
    // The same list in another order is another key: who wins differs.
    let own = try names(editor, [person])
    let ownLabels: [String] = ["name", "birth date", "shipping address", "Tier", "active", "age", "tags"]
    expectEqual(own.values.map { $0.label }, ownLabels)
    // A shape of no type answers to nothing of its own: what is typed on it is the record's.
    let none = try names(editor, [])
    expectEqual(none.title, nil)
    expectEqual(none.values.count + none.rows.count, 0)
}

@MainActor private let formulaNamesCase2 = test("a shape's key is its types in the order it lists them, each once; a type's own note, and none kept aside, has none; what is typed on it is its record's") {
    let editor = try formulaNamesEditor()
    let a = editor.addType(TypeSchemaProperty.starter, title: "A"), b = editor.addType(TypeSchemaProperty.starter, title: "B")
    let note = editor.addInstance("n", of: [b, a, b])
    let index = try require(editor.formulas)
    expectEqual(index.key(of: try record(editor, note)), FormulaNamesKey([b, a]))
    expectEqual(index.key(of: try record(editor, a)), nil)
    expectEqual(index.key(of: try record(editor, editor.addInstance("plain", of: []))), FormulaNamesKey([]))
    editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["zeta": 1, "alpha": "x", "mid": true]) } }
    let typed = try record(editor, note)
    expectEqual(index.typedKeys(of: typed), ["alpha", "mid", "zeta"])
    expectEqual(index.typed("alpha", on: typed), "x")
    expectEqual(index.typed("zeta", on: typed), 1)
    expectEqual(index.typed("nope", on: typed), nil)
    expectEqual(index.typed("alpha", on: try record(editor, a)), nil)
}

@MainActor private let formulaNamesCase3 = test("the rows of a note come after its values: each relationship row its notes get, by the name the row shows, with the arrows that declare it, its searches and the keys of what is at the other end") {
    let editor = try formulaNamesEditor()
    let person = editor.addType(#"{"properties": {"name": {"type": "string"}}}"#, title: "Person")
    let company = editor.addType(#"{"properties": {"revenue": {"type": "number"}}}"#, title: "Company")
    let employment = editor.addRelationshipType("Employment")
    let from = editor.addBond(person, employment), to = editor.addBond(employment, company)
    let shownPerson = try names(editor, [person]), shownCompany = try names(editor, [company])
    expectEqual(shownPerson.values.map(\.key), ["name"])
    let row = try require(shownPerson.rows.first)
    expectEqual(shownPerson.rows.count, 1)
    expectEqual(row.label, "employment")
    expectEqual(row.declared, [from])
    expectEqual(row.searches, [FormulaNames.Row.Search(query: ":edge-to(#\(idText(employment)), is-a):starts-at(:scope)", nearIsStart: true)])
    expectEqual(row.far, [FormulaNamesKey([company])])
    let other = try require(shownCompany.rows.first)
    expectEqual(other.label, "person")
    expectEqual(other.declared, [to])
    expectEqual(other.searches, [FormulaNames.Row.Search(query: ":edge-to(#\(idText(employment)), is-a):ends-at(:scope)", nearIsStart: false)])
    expectEqual(other.far, [FormulaNamesKey([person])])
}

@MainActor private let formulaNamesCase4 = test("a row read from both ends has a search for each, from first; the later of two rows of one name says whose it is; a row typed by name is that name") {
    let editor = try formulaNamesEditor()
    let person = editor.addType(TypeSchemaProperty.starter, title: "Person")
    let friendship = editor.addRelationshipType("Friendship")
    let kin = editor.addRelationshipType("Kin")
    // Friends of friends: a typed name on both sides, and an unnamed one; the same type at both ends of Kin.
    editor.addBond(person, friendship, name: "friends")
    editor.addBond(friendship, person, name: "friends")
    editor.addBond(person, kin)
    editor.addBond(kin, person)
    let rows = try names(editor, [person]).rows
    expectEqual(rows.map(\.label), ["friends", "kin"])
    expectEqual(rows[0].searches.map(\.nearIsStart), [true, false])
    expectEqual(rows[0].searches.map { $0.query.contains("starts-at") ? "starts" : "ends" }, ["starts", "ends"])
    expectEqual(rows[1].searches.count, 2)
    // A relationship type built on one is asked for beside it, by its own list: an arrow of a Contract is in an Employment row.
    let contract = editor.addRelationshipType("Contract", at: CGPoint(x: 700, y: 200))
    editor.addTypeLink(friendship, to: contract)
    let friends = try names(editor, [person]).rows[0]
    expectEqual(friends.searches.count, 4)
    expectEqual(Set(friends.searches.map(\.query)).count, 4)
    expect(friends.searches.allSatisfy { $0.query.contains("#\(idText(friendship))") || $0.query.contains("#\(idText(contract))") })
    // Two relationship types each give a row called `kin`: the second says its type.
    let marriage = editor.addRelationshipType("Marriage", at: CGPoint(x: 700, y: 40))
    editor.addBond(person, marriage, name: "kin")
    expectEqual(try names(editor, [person]).rows.map(\.label), ["friends", "kin", "kin · Marriage"])
}

@MainActor private let formulaNamesCase5 = test("names are made once for each list of types however many notes have it, and again after the plugin says they changed") {
    let editor = try formulaNamesEditor()
    let type = editor.addType(#"{"properties": {"a": {"type": "string"}}}"#, title: "T")
    let other = editor.addType(#"{"properties": {"b": {"type": "string"}}}"#, title: "U")
    let notes = (0..<5).map { editor.addInstance("n\($0)", of: [type]) } + [editor.addInstance("m", of: [other, type])]
    let index = try require(editor.formulas), keys = try notes.map { try require(index.key(of: try record(editor, $0))) }
    for key in keys { _ = index.names(for: key) }
    let before = index.namesMade
    for key in keys { _ = index.names(for: key) }
    expectEqual(index.namesMade, before, "kept")
    index.namesDidChange()
    for key in keys { _ = index.names(for: key) }
    expectEqual(index.namesMade - before, 3, "each type's own, and the two together")
}

/// What a note's rows are called and what it answers to in a formula: the same words, in the same order.
@MainActor private let formulaNamesCase6 = test("a value is called what its row says and a row what its row says: titles and keys in words, a name typed on an end, one read from a title, an untitled type, and the later of two of one name with its type") {
    let editor = try formulaNamesEditor()
    let book = try require(editor.rowBook)
    let base = slipTypeRecord(#"{"properties": {"shipping_address": {"type": "string"}, "URLCount": {"type": "number", "title": "How many links"}}}"#, title: "Base")
    let person = slipTypeRecord(#"{"properties": {"birthDate": {"type": "string", "format": "date"}, "kin": {"type": "string"}, "shipping_address": {"type": "string", "title": "Ships To"}}}"#, title: "Person")
    let other = slipTypeRecord(TypeSchemaProperty.starter, title: "Ærø Co")
    editor.transact { for record in [base, person, other] { $0.insert(record) } }
    editor.addTypeLink(base.id, to: person.id)
    let kin = editor.addRelationshipType("Kin"), marriage = editor.addRelationshipType("Marriage"), untitled = editor.addRelationshipType()
    let nameless = editor.addRelationshipType()
    editor.addBond(person.id, kin)
    editor.addBond(person.id, marriage, name: "kin")
    editor.addBond(person.id, marriage, name: "Best Man")
    editor.addBond(marriage, person.id, name: "Best Man")
    editor.addBond(untitled, person.id)
    editor.addBond(person.id, nameless)
    let employment = editor.addRelationshipType("Employment")
    editor.addBond(other.id, employment)
    editor.addBond(employment, person.id)
    let note = slipRecord("ann", of: [person.id])
    editor.transact { $0.insert(note) }
    let answering = try names(editor, [person.id])
    let drawn = book.rows(of: note.id).map(\.name)
    expectEqual(answering.values.map(\.label) + answering.rows.map(\.label), drawn)
    expectEqual(answering.values.map(\.label), ["Ships To", "How many links", "birth date", "kin"])
    expectEqual(Set(answering.rows.map(\.label)), ["kin", "kin · Marriage", "Best Man", "untitled", "untitled · Untitled", "ærø co"])
    // A type renamed after them, a row added before them: told, and the same again.
    editor.transact { $0.update(marriage) { $0[TitleProperty.self] = "Union" } }
    editor.transact { $0.update(nameless) { $0[TitleProperty.self] = "Boss" } }
    expectEqual(try names(editor, [person.id]).values.map(\.label) + (try names(editor, [person.id])).rows.map(\.label), book.rows(of: note.id).map(\.name))
    expect(try names(editor, [person.id]).rows.map(\.label).contains("kin · Union"))
}

@MainActor let formulaNamesTests = Suite("Formula names", [formulaNamesCase1, formulaNamesCase2, formulaNamesCase3, formulaNamesCase4, formulaNamesCase5, formulaNamesCase6])

/// How many times Formulas was told names may have changed, over `body`.
@MainActor private func told(_ editor: CanvasEditor, _ body: () -> Void) -> Int {
    let index = editor.formulas
    let before = index?.namesChangesTold ?? 0
    body()
    return (index?.namesChangesTold ?? 0) - before
}

@MainActor let formulaNamesChangeTests = Suite("Formula names, said to have changed", [
    test("a type's field, label, formula, name or what it builds on says it once, however many of them one commit changes; a note's values, a note made, moved or typed, and an arrow drawn between notes say nothing") {
        let editor = try formulaNamesEditor()
        let person = editor.addType(#"{"properties": {"name": {"type": "string"}}}"#, title: "Person")
        let parent = editor.addType(#"{"properties": {"ancestry": {"type": "string"}}}"#, title: "Parent")
        let note = editor.addInstance("ann", of: [person])
        let other = editor.addInstance("bob", of: [person])
        let writer = try require(editor.fieldDefiner)
        let schema = #"{"properties": {"name": {"type": "string"}, "age": {"type": "number"}}}"#
        expectEqual(told(editor) { editor.transact { $0.update(person) { $0[TypeSchemaProperty.self] = SchemaText(schema) } } }, 1, "a field added")
        expectEqual(told(editor) { _ = writer.renameField("age", to: "Years", in: person) }, 1, "a label")
        expectEqual(told(editor) { _ = writer.setFormula(KeptFormula(FormulaText("1 + 1")), ofField: "age", in: person) }, 1, "a formula")
        expectEqual(told(editor) { _ = writer.setFormula(KeptFormula(FormulaText("1 + 1"), draft: "1 +"), ofField: "age", in: person) }, 1, "a draft")
        expectEqual(told(editor) { editor.transact { $0.update(person) { $0[TitleProperty.self] = "People" } } }, 1, "a name")
        expectEqual(told(editor) { editor.addTypeLink(parent, to: person) }, 1, "what it builds on")
        expectEqual(told(editor) { editor.undo() }, 1, "undo")
        expectEqual(told(editor) {
            editor.transact { transaction in
                transaction.update(person) { $0[TitleProperty.self] = "Folk" }
                transaction.update(parent) { $0[TypeSchemaProperty.self] = SchemaText(#"{"properties": {"ancestry": {"type": "number"}}}"#) }
            }
        }, 1, "two types in one commit")
        // The shapes a formula's names mean are held aside from the type's fields, but a change to them is a change to the chain: a note's
        // field says its formula with them.
        expect(writer.setFormula(KeptFormula(FormulaText("n.total", names: ["n": person])), ofField: "age", in: person))
        let book = try require(editor.fieldBook)
        expectEqual(told(editor) { _ = writer.setFormula(KeptFormula(FormulaText("n.total", names: ["n": parent])), ofField: "age", in: person) }, 1, "only the names")
        expectEqual(book.fields(types: [person]).field(named: "age")?.field.formula, FormulaText("n.total", names: ["n": parent]))
        // Nothing of these changes what any note answers to.
        expectEqual(told(editor) { editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["name": "Ann"]) } } }, 0, "a value typed")
        expectEqual(told(editor) { editor.transact { $0.update(note) { $0[TitleProperty.self] = "Ann" } } }, 0, "a title")
        expectEqual(told(editor) { _ = editor.addInstance("cy", of: [person]) }, 0, "a note made")
        expectEqual(told(editor) { editor.removeTypeLink(person, from: other) }, 0, "a note's type")
        expectEqual(told(editor) { _ = editor.addBond(note, other) }, 0, "an arrow")
    },
    test("a relationship type's ends, name or mark say it; an arrow of it drawn between notes, deleted or retyped, says nothing") {
        let editor = try formulaNamesEditor()
        let person = editor.addType(TypeSchemaProperty.starter, title: "Person")
        let company = editor.addType(TypeSchemaProperty.starter, title: "Company")
        let employment = editor.addRelationshipType("Employment")
        let ann = editor.addInstance("ann", of: [person]), acme = editor.addInstance("acme", of: [company])
        var drawn: ShapeID?
        expectEqual(told(editor) { drawn = editor.addBond(person, employment) }, 1, "an end drawn")
        let end = try require(drawn)
        expectEqual(told(editor) { editor.addBond(employment, company) }, 1, "the other end")
        expectEqual(told(editor) { editor.addBond(ann, acme, of: [employment]) }, 0, "a relationship drawn")
        expectEqual(told(editor) { editor.transact { $0.update(employment) { $0[TitleProperty.self] = "Job" } } }, 1, "the type's name: a row is called by it")
        expectEqual(told(editor) { editor.transact { $0.update(end, as: Bond.self) { $0.props.text = MentionText(plain: "post") } } }, 1, "an end named")
        expectEqual(told(editor) { editor.transact { $0.update(employment) { $0[RelationshipProperty.self] = nil } } }, 1, "the mark taken away")
        expectEqual(told(editor) { editor.transact { $0.update(employment) { $0[RelationshipProperty.self] = true } } }, 1, "and given")
        expectEqual(told(editor) { editor.transact { $0.delete([end]) } }, 1, "an end deleted")
        editor.undo()
        // Shapes drag, and every hover draws and changes arrows held by a session: none of it is a name.
        expectEqual(told(editor) { editor.transact { $0.update(ann) { $0.box = CGRect(x: 900, y: 900, width: 240, height: 52) } } }, 0, "a drag")
    },
])

@MainActor let formulaNamesMoreChangeTests = Suite("Formula names, each change said once", [
    test("the order of a type's fields, a field's kind, a choice's options, a field taken out, and the redo of any of them") {
        let editor = try formulaNamesEditor()
        let type = editor.addType(#"{"properties": {"a": {"type": "number"}, "b": {"enum": ["x"]}}}"#, title: "T")
        let writer = try require(editor.fieldDefiner)
        @MainActor func said(_ what: String, _ body: () -> Void, _ now: (FormulaNames) -> Bool) throws {
            expectEqual(told(editor, body), 1, what)
            expect(now(try names(editor, [type])), what)
        }
        try said("order", { editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"properties": {"b": {"enum": ["x"]}, "a": {"type": "number"}}}"#) } } }) { $0.values.map(\.key) == ["b", "a"] }
        try said("kind", { writer.changeKind(of: "a", to: .yesNo, in: type) }) { $0.values[1].kind == .yesNo }
        try said("an option", { writer.addOption("y", to: "b", in: type) }) { $0.values[0].kind == .choice([.text("x"), .text("y")]) }
        try said("an option renamed", { writer.renameOption(at: 0, to: "z", of: "b", in: type) }) { $0.values[0].kind == .choice([.text("z"), .text("y")]) }
        try said("a field taken out", { writer.removeField("a", from: type) }) { $0.values.map(\.key) == ["b"] }
        try said("undo", { editor.undo() }) { $0.values.map(\.key) == ["b", "a"] }
        try said("redo", { editor.redo() }) { $0.values.map(\.key) == ["b"] }
        try said("text that isn't JSON yet, under which the rows stand", { editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = "{" } } }) { $0.values.map(\.key) == ["b"] }
    },
    test("an end drawn to another type, its rule, the ends in another order, a type deleted and brought back, one moved to another board, and a note made a type") {
        let pocket = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pocket(CGRect(x: 0, y: 1200, width: 100, height: 100))))
        let editor = try formulaNamesEditor(file: CanvasFile(root: CanvasDocument(shapes: [pocket]), children: [pocket.id: CanvasDocument()]))
        let person = editor.addType(#"{"properties": {"name": {"type": "string"}}}"#, title: "Person")
        let company = editor.addType(TypeSchemaProperty.starter, title: "Company"), club = editor.addType(TypeSchemaProperty.starter, title: "Club")
        let job = editor.addRelationshipType("Job")
        editor.addBond(person, job)
        let end = editor.addBond(job, company), second = editor.addBond(job, club)
        let note = editor.addInstance("a word", of: [])
        @MainActor func far() throws -> [ShapeID] { try names(editor, [person]).rows.first?.far.flatMap(\.givers) ?? [] }
        expectEqual(try far(), [company, club])
        expectEqual(told(editor) { editor.transact { $0.move(end, above: second) } }, 1, "the ends in another order")
        expectEqual(try far(), [club, company])
        expectEqual(told(editor) { editor.transact { $0.update(end, as: Bond.self) { $0.props.to = person } } }, 1, "another end")
        expectEqual(try far(), [club, person])
        expectEqual(told(editor) { editor.undo() }, 1, "undo")
        expectEqual(told(editor) { editor.transact { $0.update(end) { $0[RelationshipEndProperty.self] = EndRule(needed: true, onlyOne: true) } } }, 1, "a rule")
        expectEqual(told(editor) { editor.transact { $0.delete([club]) } }, 1, "a type deleted")
        expectEqual(try far(), [company])
        expectEqual(told(editor) { editor.undo() }, 1, "and brought back")
        expectEqual(try far(), [club, company])
        _ = try names(editor, [note])
        expectEqual(told(editor) { editor.transact { $0.update(note) { $0[TypeSchemaProperty.self] = #"{"properties": {"a": {"type": "number"}}}"# } } }, 1, "a note made a type")
        expectEqual(try names(editor, [note]).values.map(\.key), ["a"])
        // On another board a type is the type it was: nothing it gives is another, whether or not it is said.
        let before = try names(editor, [person])
        _ = editor.transact("Move") { $0.move([note], toBoardOwnedBy: pocket.id) }
        expectEqual(try names(editor, [person]), before)
        expectEqual(told(editor) { editor.transact(on: BoardID(owner: pocket.id), "Rename") { $0.update(note) { $0[TitleProperty.self] = "Word" } } }, 1, "a type on a board not shown")
        expectEqual(try names(editor, [note]).title, "Word")
    },
    test("a key pressed in a note's words, and in a type's, makes no names again; nor does a board shown") {
        let pocket = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pocket(CGRect(x: 0, y: 1200, width: 100, height: 100))))
        let editor = try formulaNamesEditor(file: CanvasFile(root: CanvasDocument(shapes: [pocket]), children: [pocket.id: CanvasDocument()]))
        let person = editor.addType(#"{"properties": {"name": {"type": "string"}}}"#, title: "Person")
        let job = editor.addRelationshipType("Job")
        editor.addBond(person, job)
        let ann = editor.addInstance("ann", of: [person]), bob = editor.addInstance("bob", of: [person])
        let arrow = editor.addBond(ann, bob, of: [job])
        let index = try require(editor.formulas)
        _ = try names(editor, [person])
        let made = index.namesMade
        @MainActor func type(_ id: ShapeID) {
            for text in ["a", "an", "ann", "ann ", "ann l"] {
                editor.transact { $0.update(id, as: Memo.self) { $0.props.text = MentionText(plain: text) } }
                _ = try? names(editor, [person])
            }
        }
        expectEqual(told(editor) { type(ann) }, 0, "a note's words")
        expectEqual(told(editor) { type(person) }, 0, "a titled type's words")
        expectEqual(told(editor) { editor.transact { $0.update(arrow, as: Bond.self) { $0.props.text = MentionText(plain: "since 2020") } } }, 0, "an arrow's words")
        expectEqual(told(editor) { expect(editor.showBoard(BoardID(owner: pocket.id))); expect(editor.showBoard(.root)) }, 0, "a board shown")
        _ = try names(editor, [person])
        expectEqual(index.namesMade, made)
    },
    test("a drag of an end's arrow says nothing as it hovers, and once where it is let go") {
        let editor = try formulaNamesEditor()
        let person = editor.addType(TypeSchemaProperty.starter, title: "Person"), company = editor.addType(TypeSchemaProperty.starter, title: "Company")
        let job = editor.addRelationshipType("Job")
        editor.addBond(person, job)
        let end = editor.addBond(job, person)
        _ = try names(editor, [company])
        editor.session = HeldArrow(end)
        expectEqual(told(editor) {
            for over in [company, person, company] { editor.transact("Hover") { $0.update(end, as: Bond.self) { $0.props.to = over } } }
        }, 0, "hovering")
        expectEqual(told(editor) {
            editor.connectionReleased(end)
            editor.session = nil
        }, 1, "let go")
        expectEqual(try names(editor, [company]).rows.map(\.label), ["person"])
    },
    test("a file put in place gives its own names") {
        let editor = try formulaNamesEditor()
        let type = editor.addType(#"{"properties": {"a": {"type": "number"}}}"#, title: "T")
        expectEqual(try names(editor, [type]).values.map(\.key), ["a"])
        var record = try require(editor.document[type])
        record[TypeSchemaProperty.self] = #"{"properties": {"b": {"type": "number"}}}"#
        let other = CanvasFile(root: CanvasDocument(shapes: [record]))
        expect(told(editor) { editor.replaceFile(with: other) } >= 1)
        expectEqual(try names(editor, [type]).values.map(\.key), ["b"])
    },
])

/// Everything that can change what a list of types answers to, done at random, and after each what the index keeps against what it
/// makes afresh: a change that is not said leaves the names kept as they were.
@MainActor private func namesKept(seed: UInt64, steps: Int) throws -> Int {
    var dice = Dice(state: seed &* 104729)
    let pocket = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pocket(CGRect(x: 0, y: 1200, width: 100, height: 100))))
    let editor = try formulaNamesEditor(file: CanvasFile(root: CanvasDocument(shapes: [pocket]), children: [pocket.id: CanvasDocument()]))
    let index = try require(editor.formulas), writer = try require(editor.fieldDefiner)
    let schema = #"{"properties": {"a": {"type": "number"}, "b": {"enum": ["x", "y"]}}}"#
    let plain = ["A", "B", "C"].map { editor.addType(schema, title: $0) }, relations = ["E", "F"].map { editor.addRelationshipType($0) }
    let word = editor.addInstance("a word", of: [])
    var ends = [editor.addBond(plain[0], relations[0]), editor.addBond(relations[0], plain[1])]
    let pill = editor.addRelay(standingFor: [plain[2]])
    let lists = plain.map { [$0] } + [[plain[0], plain[1]], [plain[2], plain[0]], [word], [relations[1]], [word, plain[1]]]
    @MainActor func kept() throws -> [FormulaNames] { try lists.map { try names(editor, $0) } }
    var before = try kept(), moved = 0, log: [String] = []
    for step in 0..<steps {
        let type = dice.pick(plain + [relations[0]]), end = dice.pick(ends), name = dice.pick(["", "x", "y", "Kin"])
        let chosen = dice.next(25)
        switch chosen {
        case 0: writer.addField(named: "f\(step)", kind: .number, to: type)
        case 1: writer.removeField("a", from: type)
        case 2: writer.changeKind(of: "a", to: dice.pick([.text, .yesNo, .date, .choice, .number]), in: type)
        case 3: writer.renameField("a", to: "Name \(step)", in: type)
        case 4: writer.addOption("o\(step)", to: "b", in: type)
        case 5: writer.renameOption(at: 0, to: "r\(step)", of: "b", in: type)
        case 6: writer.setFormula(KeptFormula(FormulaText("\(step)", names: ["n": dice.pick(ends)])), ofField: "a", in: type)
        case 7: // The fields in another order, and nothing else.
            editor.transact { transaction in
                transaction.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"properties": {"b": {"enum": ["x", "y"]}, "a": {"type": "number"}}}"#) }
            }
        case 8: editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(dice.pick([schema, "{", "[]"])) } }
        case 9: editor.transact { $0.update(type) { $0[TitleProperty.self] = dice.pick(["One", "Two", "Kin", nil]) } }
        case 10: if editor.document[type] != nil, editor.document[plain[0]] != nil, type != plain[0] { editor.addTypeLink(plain[0], to: type) }
        case 11: editor.removeTypeLink(plain[0], from: type)
        case 12: ends.append(dice.next(2) == 0 ? editor.addBond(dice.pick(plain + [pill]), dice.pick(relations), name: name) : editor.addBond(dice.pick(relations), dice.pick(plain + [pill]), name: name))
        case 13: editor.transact { $0.update(end, as: Bond.self) { $0.props.text = MentionText(plain: name) } }
        case 14: editor.transact { $0.update(end, as: Bond.self) { $0.props.from = dice.pick(plain + relations) } }
        case 15: editor.transact { $0.update(end, as: Bond.self) { $0.props.to = dice.pick(plain + relations) } }
        case 16: editor.transact { $0.update(end) { $0[RelationshipEndProperty.self] = EndRule(needed: true, onlyOne: dice.next(2) == 0) } }
        case 17: editor.transact { $0.update(dice.pick(relations)) { $0[RelationshipProperty.self] = dice.next(2) == 0 ? true : nil } }
        case 18: editor.transact { $0.delete([dice.pick(ends + plain)]) }
        case 19: if editor.document[end] != nil, editor.document[ends[0]] != nil, end != ends[0] { editor.transact { $0.move(end, above: ends[0]) } }
        case 20: editor.transact { $0.update(word) { $0[TypeSchemaProperty.self] = dice.next(3) == 0 ? nil : SchemaText(schema) } }
        case 21: if editor.document[type] != nil { _ = editor.transact("Move") { $0.move([type], toBoardOwnedBy: pocket.id) } }
        case 22: editor.transact { $0.update(dice.pick(plain)) { $0.meta[Open.self] = dice.next(2) == 0 ? true : nil } }
        case 23: editor.redo()
        default: editor.undo()
        }
        log.append("\(chosen)")
        let now = try kept()
        index.namesDidChange()
        let fresh = try kept()
        for (place, list) in lists.enumerated() where now[place] != fresh[place] {
            expect(false, "seed \(seed) step \(step) after \(log.suffix(4)): the names of list \(place) (\(list.count)) were kept as they were: "
                + "\(now[place].values.map(\.label)) \(now[place].rows.map(\.label)), and are \(fresh[place].values.map(\.label)) \(fresh[place].rows.map(\.label))")
            return moved
        }
        if now != before { moved += 1 }
        before = now
    }
    return moved
}

@MainActor let formulaNamesKeptTests = Suite("Formula names, kept against made afresh", [
    test("whatever is done to types and relationships (fields, their order, kinds, choices and formulas, names, what builds on what, ends drawn, re-aimed, named, ruled and restacked, marks, shapes deleted, moved to another board and made types, pills, undo and redo), the names kept are the names there are") {
        var moved = 0
        for seed in UInt64(1)...24 { moved += try namesKept(seed: seed, steps: 70) }
        expect(moved > 400, "the names moved \(moved) times")
    },
])

// MARK: A row's searches find the arrows the relationship index shows in it

private struct Dice {
    var state: UInt64
    mutating func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
    mutating func pick<T>(_ items: [T]) -> T { items[next(items.count)] }
}

/// The arrows `names`' search finds for `note`, by the query engine, with `:scope` the note.
@MainActor private func found(_ search: FormulaNames.Row.Search, for note: ShapeID, on editor: CanvasEditor) throws -> Set<ShapeID> {
    let text = search.query.replacingOccurrences(of: ":scope", with: "#" + idText(note))
    return Set(try queried(text, on: editor).rows.map(\.id))
}

/// A board of random relationships: plain types, relationship types (one built on another, and a plain type built on one), the
/// arrows between types that end them, notes of random types and arrows between notes of random relationship types, then edits.
@MainActor private func randomBoard(seed: UInt64) throws -> (editor: CanvasEditor, notes: [ShapeID]) {
    var dice = Dice(state: seed)
    let editor = try formulaNamesEditor()
    let plain = ["A", "B", "C"].map { editor.addType(TypeSchemaProperty.starter, title: $0) }
    let relations = ["E1", "E2", "E3"].map { editor.addRelationshipType($0) }
    // The third builds on the first, as a Contract is an Employment.
    editor.addTypeLink(relations[0], to: relations[2])
    let unmarked = editor.addType(TypeSchemaProperty.starter, title: "Plain")
    editor.addTypeLink(relations[1], to: unmarked)
    let builders = [plain[0], plain[1]]
    editor.addTypeLink(plain[2], to: builders[1])
    var ends: [ShapeID] = []
    for relation in relations {
        for _ in 0..<dice.next(4) {
            let name = dice.pick(["", "", "x", "y"])
            if dice.next(2) == 0 { ends.append(editor.addBond(dice.pick(plain), relation, name: name)) } else { ends.append(editor.addBond(relation, dice.pick(plain), name: name)) }
        }
    }
    var notes: [ShapeID] = []
    for n in 0..<10 {
        var types: [ShapeID] = []
        for _ in 0..<dice.next(3) { types.append(dice.pick(plain)) }
        notes.append(editor.addInstance("n\(n)", of: types, at: CGPoint(x: 40 + n * 30, y: 600)))
    }
    var arrows: [ShapeID] = []
    let kinds = relations + [unmarked]
    for _ in 0..<18 {
        let types = (0..<(1 + dice.next(2))).map { _ in dice.pick(kinds) }
        arrows.append(editor.addBond(dice.pick(notes), dice.pick(notes), of: types))
    }
    for _ in 0..<6 {
        switch dice.next(5) {
        case 0: editor.transact { $0.delete([dice.pick(arrows)]) }
        case 1: editor.addTypeLink(dice.pick(plain), to: dice.pick(notes))
        case 2: if !ends.isEmpty { editor.transact { $0.delete([dice.pick(ends)]) } }
        case 3: editor.transact { $0.update(dice.pick(relations)) { $0[RelationshipProperty.self] = nil } }
        default: editor.undo()
        }
    }
    return (editor, notes)
}

/// A board with everything that decides what is in a row: types four deep and of two parents, relationship types built on each other as
/// deep and one that is no relationship type between them, ends on both sides, on one and on none, drawn to a type or to a pill that
/// stands for it, notes of no type and of several, pills that may stand for their note, that may not, for two, and for none, and
/// arrows from a note to another, to itself, to its own pill and with a free end. Then edits of all of them.
@MainActor private func wideBoard(seed: UInt64) throws -> (editor: CanvasEditor, notes: [ShapeID]) {
    var dice = Dice(state: seed &* 7919)
    let editor = try formulaNamesEditor()
    let plain = ["A", "B", "C", "D"].map { editor.addType(TypeSchemaProperty.starter, title: $0) }
    for (child, parent) in [(1, 0), (2, 1), (3, 2), (3, 0)] where dice.next(4) > 0 { editor.addTypeLink(plain[parent], to: plain[child]) }
    let relations = ["E1", "E2", "E3", "E4"].map { editor.addRelationshipType($0) }
    let unmarked = editor.addType(TypeSchemaProperty.starter, title: "Between")
    for (child, parent) in [(2, 0), (3, 2), (3, 1)] where dice.next(4) > 0 { editor.addTypeLink(relations[parent], to: relations[child]) }
    editor.addTypeLink(relations[0], to: unmarked)
    if dice.next(2) == 0 { editor.addTypeLink(unmarked, to: relations[1]) }
    let typePills = plain.prefix(2).map { type in
        editor.open(type)
        return editor.addRelay(standingFor: [type])
    }
    var ends: [ShapeID] = []
    for relation in relations {
        for _ in 0..<dice.next(5) {
            let name = dice.pick(["", "", "x", "y"]), type = dice.pick(plain + typePills)
            ends.append(dice.next(2) == 0 ? editor.addBond(type, relation, name: name) : editor.addBond(relation, type, name: name))
        }
    }
    let notes = (0..<8).map { n in
        editor.addInstance("n\(n)", of: (0..<dice.next(4)).map { _ in dice.pick(plain) }, at: CGPoint(x: 40 + n * 30, y: 600))
    }
    for note in notes where dice.next(3) > 0 { editor.open(note) }
    var pills = notes.prefix(5).map { editor.addRelay(standingFor: [$0]) }
    pills += [editor.addRelay(standingFor: [dice.pick(notes), dice.pick(notes)]), editor.addRelay(standingFor: [])]
    let places = notes + pills, kinds = relations + [unmarked]
    func types() -> [ShapeID] { (0..<(1 + dice.next(2))).map { _ in dice.pick(kinds) } }
    var arrows = (0..<24).map { _ in editor.addBond(dice.pick(places), dice.pick(places), of: types()) }
    arrows.append(editor.addBond(notes[0], notes[0], of: types()))
    arrows.append(editor.addBond(notes[1], pills[1], of: types()))
    arrows.append(editor.addBond(notes[2], nil, of: types()))
    for _ in 0..<10 {
        switch dice.next(10) {
        case 0: editor.transact { $0.delete([dice.pick(arrows)]) }
        case 1: editor.addTypeLink(dice.pick(plain), to: dice.pick(notes))
        case 2: if !ends.isEmpty { editor.transact { $0.delete([dice.pick(ends)]) } }
        case 3: editor.transact { $0.update(dice.pick(relations)) { $0[RelationshipProperty.self] = nil } }
        case 4: editor.transact { $0.update(dice.pick(relations)) { $0[RelationshipProperty.self] = true } }
        case 5: editor.transact { $0.update(dice.pick(notes)) { $0.meta[Open.self] = nil } }
        case 6: editor.transact { $0.update(dice.pick(arrows), as: Bond.self) { $0.props.to = dice.pick(places) } }
        case 7: editor.transact { $0.delete([dice.pick(pills)]) }
        case 8: if !ends.isEmpty { editor.transact { $0.update(dice.pick(ends), as: Bond.self) { $0.props.from = dice.pick(plain + relations) } } }
        default: editor.undo()
        }
    }
    return (editor, notes.filter { editor.document[$0] != nil })
}

/// A pill that stands for whatever is provided for what it asks, as a reference with a query stands for what the query finds.
private struct Finder: BoxShapeProps {
    static let kind: ShapeKind = "finder"
    static let properties = Properties<Finder> { Property("frame", \.frame).required() }
    var frame = CGRect(x: 0, y: 0, width: 100, height: 32)
}

private struct FinderDefinition {}

extension FinderDefinition: ShapeDefinition {
    func render(_: ShapeRecord<Finder>, in _: RenderContext) {}
}

@MainActor let formulaSearchTests = Suite("Formula rows' searches", [
    test("a pill that finds shapes is where the two part: the search takes an arrow at it as one at each shape it finds, where the found note's row shows none and the other end's row shows the pill") {
        let editor = try formulaNamesEditor(more: [Contributor(id: "finders") { registrar in
            registrar.shape(FinderDefinition()) { finder in finder.standsIn { _, _ in .provided(ForwardingKey("all")) } }
        }])
        let person = editor.addType(TypeSchemaProperty.starter, title: "Person"), job = editor.addRelationshipType("Job")
        editor.addBond(person, job)
        let ann = editor.addInstance("ann", of: [person]), bob = editor.addInstance("bob", of: [person])
        let finder = AnyShapeRecord(ShapeRecord(id: ShapeID(), Finder()))
        editor.transact { $0.insert(finder) }
        let arrow = editor.addBond(finder.id, bob, of: [job]), other = editor.addBond(bob, finder.id, of: [job])
        try require(editor.topology).provide([finder.id: ProvidedForwarding(key: ForwardingKey("all"), shapes: [ann], revision: 1)])
        let row = try require(try names(editor, [person]).rows.first), relationships = try require(editor.relationships)
        let held = try require(relationships.rows(for: [person], isType: false).first)
        expectEqual(try found(row.searches[0], for: ann, on: editor), [arrow])
        expectEqual(relationships.relations(of: ann, in: held).map(\.arrow), [])
        expectEqual(try found(row.searches[0], for: bob, on: editor), [other])
        expectEqual(relationships.relations(of: bob, in: held).map(\.far), [ReadEnd(literal: finder.id, reading: .query(called: nil))])
    },
    test("the same through pills, ends left open, types and relationship types built on each other and notes of several: the searches find the row's arrows, and each arrow's edge leads to the shape the row reads at its far end") {
        var checked = 0, throughPills = 0, several = 0, unread = 0, loops = 0
        for seed in UInt64(1)...40 {
            let (editor, notes) = try wideBoard(seed: seed)
            let index = try require(editor.formulas), relationships = try require(editor.relationships), topology = try require(editor.topology)
            for note in notes {
                let key = try require(index.key(of: try record(editor, note)))
                let rows = try require(index.names(for: key)).rows, indexed = relationships.rows(for: key.givers, isType: false)
                expectEqual(rows.map(\.declared), indexed.map(\.carriers), "seed \(seed)")
                for (row, held) in zip(rows, indexed) {
                    let relations = relationships.relations(of: note, in: held)
                    var searched: [ShapeID: Set<ShapeID>] = [:]
                    for search in row.searches {
                        for arrow in try found(search, for: note, on: editor) {
                            let edges = topology.edges(carriedBy: arrow).filter { $0.isConnection && (search.nearIsStart ? $0.source : $0.target) == note }
                            searched[arrow, default: []].formUnion(edges.map { search.nearIsStart ? $0.target : $0.source })
                        }
                    }
                    expectEqual(Set(searched.keys), Set(relations.map(\.arrow)), "seed \(seed), \(row.label)")
                    for relation in relations {
                        let far = searched[relation.arrow] ?? []
                        if case .note(let shape) = relation.far.reading {
                            expect(far.contains(shape), "seed \(seed), \(row.label): the row reads \(shape), the edge leads to \(far)")
                            if row.searches.allSatisfy({ $0.nearIsStart == row.searches[0].nearIsStart }) { expectEqual(far.count, 1, "seed \(seed), \(row.label)") }
                            if relation.far.via != nil { throughPills += 1 }
                            if shape == note { loops += 1 }
                        } else {
                            unread += 1
                        }
                        checked += 1
                    }
                    if key.givers.count > 1 { several += relations.count }
                }
            }
        }
        expect(checked > 400 && throughPills > 50 && several > 50 && unread > 10 && loops > 5,
               "\(checked) relations: \(throughPills) read through a pill, \(several) of notes of several types, \(unread) not read, \(loops) of a note to itself")
    },
    test("on random boards, for every note and every row of its names, the arrows its searches find are the arrows the relationship index shows in the row") {
        var checked = 0
        for seed in UInt64(1)...30 {
            let (editor, notes) = try randomBoard(seed: seed)
            let index = try require(editor.formulas), relationships = try require(editor.relationships)
            for note in notes {
                let shape = try record(editor, note)
                let key = try require(index.key(of: shape))
                let rows = try require(index.names(for: key)).rows
                let indexed = relationships.rows(for: key.givers, isType: false)
                expectEqual(rows.count, indexed.count, "seed \(seed)")
                for (row, held) in zip(rows, indexed) {
                    let expected = Set(relationships.relations(of: note, in: held).map(\.arrow))
                    var searched: Set<ShapeID> = []
                    for search in row.searches { searched.formUnion(try found(search, for: note, on: editor)) }
                    expectEqual(searched, expected, "seed \(seed), \(row.label)")
                    checked += expected.count
                }
            }
        }
        expect(checked > 100, "the boards held \(checked) arrows in rows")
    },
])

// MARK: What a value reads as

@MainActor let formulaShownTests = Suite("Formula answers laid over values", [
    test("the answers fill the slots that have no typed value, each telling it is worked out, and a problem is kept as the trouble") {
        let typed = FieldValues(["name": "Ann", "total": 90])
        let problem = FormulaProblem(.value, short: "words", message: "Words are not a number.")
        let answers: [String: FormulaAnswer] = [
            "total": FormulaAnswer(.value(.number(48.5)), source: .own),
            "average": FormulaAnswer(.value(.number(48.5)), source: .giver(ShapeID())),
            "due": FormulaAnswer(.value(.day(FormulaDay(iso: "2026-12-31")!)), source: .own),
            "late": FormulaAnswer(.value(.yes(false)), source: .own),
            "empty": FormulaAnswer(.value(.blank), source: .own),
            "broken": FormulaAnswer(.problem(problem), source: .own),
            "$color": FormulaAnswer(.value(.text("red")), source: .own),
        ]
        let shown = ShownValues(typed: typed, answers: answers)
        expectEqual(shown.values["name"], "Ann")
        expectEqual(shown.values["total"], 90, "what is typed stands over the formula")
        expectEqual(shown.values["average"], 48.5)
        expectEqual(shown.values["due"], "2026-12-31")
        expectEqual(shown.values["late"], false)
        expectEqual(shown.values["empty"], nil, "a blank answer shows nothing")
        expectEqual(shown.values["$color"], nil, "a property's answer is no value")
        expectEqual(shown.workedOut, ["average", "due", "late"])
        expect(shown.isWorkedOut("due") && !shown.isWorkedOut("total") && !shown.isWorkedOut("name"))
        expectEqual(shown.problems, ["broken": problem])
        expectEqual(ShownValues(typed: typed).values, typed)
        expectEqual(ShownValues().values, FieldValues())
    },
    test("a shape an answer holds is its title, a list its items' and a group its members'") {
        let first = ShapeID(), second = ShapeID()
        let answers: [String: FormulaAnswer] = [
            "owner": FormulaAnswer(.value(.shape(first)), source: .own),
            "peers": FormulaAnswer(.value(.list([.shape(first), .shape(second), .number(2)])), source: .own),
            "gone": FormulaAnswer(.value(.shape(ShapeID())), source: .own),
        ]
        let shown = ShownValues(answers: answers) { $0 == first ? "Ann" : $0 == second ? "Bo" : nil }
        expectEqual(shown.values["owner"], "Ann")
        expectEqual(shown.values["peers"], ["Ann", "Bo", 2])
        expectEqual(shown.values["gone"], nil, "a title of nothing is no value")
    },
    test("a shape's shown values with no answers are what is typed on it, and a reading's book holds none") {
        let editor = try formulaNamesEditor()
        let type = editor.addType(#"{"properties": {"a": {"type": "string"}}}"#, title: "T")
        let note = editor.addInstance("n", of: [type])
        editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["a": "x"]) } }
        let book = try require(editor.fieldBook)
        let shown = book.shown(of: try record(editor, note))
        expectEqual(shown.values, FieldValues(["a": "x"]))
        expect(shown.workedOut.isEmpty && shown.problems.isEmpty)
        expectEqual(book.shown(of: try record(editor, type)).values, FieldValues())
    },
])
