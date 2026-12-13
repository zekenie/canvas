import Canvas
import CanvasRPC
import Foundation
import Formulas

/// Where a type keeps the formulas of its fields, and reading and writing them as text. A field holds its formula beside its
/// kind (`"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}`), and a formula left half written
/// beside it (`x-canvas-draft`). What its names mean by id is held aside, in a directive of the same schema
/// (`HeldDirective`, `registrar.typeDirective`): `"$formulas": {"const": {"averageOrder": {"names": {"orders": "7C1E…"}}}}`, by
/// field, so a rename changes nothing and a copy of the type names the copies of what it was copied with. No model is sent
/// the directive or a draft (`HeldDirectives`); a person sees both in the type's JSON, as the rest of it.
public enum TypeFormulaBook {
    /// The directive's name: `$formulas`.
    public static let directive = "formulas"
    /// The keyword in a field that says its formula, and the one that says a formula left half written.
    public static let keyword = "x-canvas-formula"
    public static let draftKeyword = "x-canvas-draft"
    static let held = HeldDirective(name: directive)

    /// The shapes a field's formula names, by field and then by the name as the formula writes it. None for text that isn't a
    /// JSON object, a schema without the directive, or a member of it that isn't one.
    public static func names(inSchema text: String) -> [String: [String: ShapeID]] {
        guard text.contains(held.key), let root = try? JSONReader.read(text), root.isObject else { return [:] }
        return names(in: root)
    }

    static func names(in root: JSONNode) -> [String: [String: ShapeID]] {
        var found: [String: [String: ShapeID]] = [:]
        for entry in entries(in: root) { found[entry.field] = Dictionary(entry.names.map { ($0.name, $0.shape) }, uniquingKeysWith: { _, last in last }) }
        return found
    }

    /// Whether two texts of a schema that say the same but for what is held aside differ in what their fields say of formulas:
    /// the shapes the names mean, or a draft.
    static func heldDiffers(_ a: String, _ b: String) -> Bool {
        guard a != b else { return false }
        if a.contains(held.key) || b.contains(held.key), held.constant(in: a) != held.constant(in: b) { return true }
        if (a.contains(keyword) || b.contains(keyword) || a.contains(draftKeyword) || b.contains(draftKeyword)), directiveFormulas(inSchema: a) != directiveFormulas(inSchema: b) { return true }
        return (a.contains(draftKeyword) || b.contains(draftKeyword)) && drafts(in: a) != drafts(in: b)
    }

    /// Whether two texts of a schema differ in the formula that colors the type's shapes.
    static func colorFormulaDiffers(_ a: String, _ b: String) -> Bool {
        guard a != b, a.contains(TypeColorDirective.key) || b.contains(TypeColorDirective.key) else { return false }
        return directiveFormulas(inSchema: a)[TypeColorDirective.key] != directiveFormulas(inSchema: b)[TypeColorDirective.key]
    }

    /// One field's names, as the directive writes them.
    struct Entry {
        var field: String
        var names: [(name: String, shape: ShapeID)]
    }

    /// The directive's entries in the order written; a name that isn't an id, and an entry with no name left, are left out.
    static func entries(in root: JSONNode) -> [Entry] {
        guard let constant = held.member(in: root)?.members?.last(where: { $0.key == HeldDirective.keyword })?.value,
              let fields = constant.members else { return [] }
        var found: [Entry] = []
        for field in fields {
            let names: [(name: String, shape: ShapeID)] = (field.value["names"]?.members ?? []).compactMap { member in
                member.value.string.flatMap { UUID(uuidString: $0) }.map { (member.key, ShapeID($0)) }
            }
            if !names.isEmpty { found.append(Entry(field: field.key, names: names)) }
        }
        return found
    }

    /// The directive's `const` as written: a field a member, with its names.
    private static func literal(of entries: [Entry]) -> String {
        let fields = entries.map { entry in
            let names = entry.names.map { "\(JSONReader.literal($0.name)): \(JSONReader.literal($0.shape.rawValue.uuidString))" }
            return "\(JSONReader.literal(entry.field)): {\"names\": {\(names.joined(separator: ", "))}}"
        }
        return "{\(fields.joined(separator: ", "))}"
    }

    /// `text` with the directive saying `entries` (none takes the member away), the rest of the text as typed; nil when it isn't a
    /// JSON object or its `properties` isn't one.
    static func text(_ text: String, settingNames entries: [Entry]) -> String? {
        held.text(text, setting: entries.isEmpty ? nil : literal(of: entries))
    }

    /// `text` with the field's formula and draft as `kept` says them (a nil one, and one of nothing but spaces, which says none,
    /// takes its keyword away; the formula's names are held aside, in the directive), the rest of the text as typed: a keyword
    /// is put after the field's other members. Nil when the text isn't a JSON object, or has no such field.
    public static func text(_ text: String, setting kept: KeptFormula, ofField field: String) -> String? {
        guard SchemaDirectives.isField(field), fieldNode(field, in: text) != nil else { return nil }
        return setting(kept, ofMember: field, in: text)
    }

    /// The same for what a directive of the type says of a formula (`$color`, `$title`: `x-canvas-formula` in its member, beside
    /// what else the member says). The member is made where it is not, and taken away when nothing is left in it. Nil when the text
    /// isn't a JSON object or its `properties` isn't one, and for a key that is no directive's.
    public static func text(_ text: String, setting kept: KeptFormula, ofDirective key: String) -> String? {
        guard let name = SchemaDirectives.name(key) else { return nil }
        let wants = kept.formula.map { !isBlank($0.text) } == true || kept.draft.map { !isBlank($0) } == true
        let directive = HeldDirective(name: name)
        var written = text
        if fieldNode(key, in: text) == nil {
            guard wants else { return (try? JSONReader.read(text))?.isObject == true ? text : nil }
            guard let made = directive.ensured(in: text) else { return nil }
            written = made
        }
        guard let set = setting(kept, ofMember: key, in: written) else { return nil }
        written = set
        if let node = fieldNode(key, in: written), node.members?.isEmpty == true { written = directive.removed(from: written) ?? written }
        return written
    }

    private static func setting(_ kept: KeptFormula, ofMember field: String, in text: String) -> String? {
        let formula = kept.formula.flatMap { isBlank($0.text) ? nil : $0 }
        var written = text
        for (keyword, value) in [(keyword, formula?.text), (draftKeyword, kept.draft)] {
            guard let next = setting(keyword, to: value, ofField: field, in: written) else { return nil }
            written = next
        }
        guard let root = try? JSONReader.read(written) else { return nil }
        var entries = entries(in: root)
        let names = (formula?.names ?? [:]).sorted { $0.key < $1.key }.map { (name: $0.key, shape: $0.value) }
        let entry = names.isEmpty ? nil : Entry(field: field, names: names)
        if let place = entries.firstIndex(where: { $0.field == field }) {
            if let entry { entries[place] = entry } else { entries.remove(at: place) }
        } else if let entry {
            entries.append(entry)
        }
        return self.text(written, settingNames: entries)
    }

    /// The formula and the draft a directive's member says, with the shapes its names mean; nil for a member that says neither.
    static func kept(inDirective member: SchemaValue, names: [String: ShapeID]) -> KeptFormula? {
        func said(_ keyword: String) -> String? { member[keyword]?.string.flatMap { isBlank($0) ? nil : $0 } }
        let formula = said(keyword), draft = said(draftKeyword)
        guard formula != nil || draft != nil else { return nil }
        return KeptFormula(formula.map { FormulaText($0, names: names) }, draft: draft)
    }

    /// What each directive of a schema's text says of a formula, by key.
    static func directiveFormulas(inSchema text: String) -> [String: KeptFormula] {
        guard text.contains(keyword) || text.contains(draftKeyword), let root = try? JSONReader.read(text), root.isObject else { return [:] }
        let names = names(in: root)
        var found: [String: KeptFormula] = [:]
        for member in root["properties"]?.members ?? [] where !SchemaDirectives.isField(member.key) {
            if let kept = kept(inDirective: SchemaValue(member.value), names: names[member.key] ?? [:]) { found[member.key] = kept }
        }
        return found
    }

    /// Whether a formula's text says none.
    static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    /// `text` with the member `keyword` of the field saying `value`, or without it for nil or a blank one.
    private static func setting(_ keyword: String, to value: String?, ofField field: String, in text: String) -> String? {
        var text = text
        guard let value, !isBlank(value) else {
            // One a pass, the last first: a field holds one, and rarely two.
            while let node = fieldNode(field, in: text), let members = node.members, let i = members.lastIndex(where: { $0.key == keyword }) {
                text = HeldDirective.removing(member: i, of: node, in: text)
            }
            return text
        }
        guard let node = fieldNode(field, in: text), let members = node.members else { return nil }
        let literal = JSONReader.literal(value)
        if let member = members.last(where: { $0.key == keyword }) { return HeldDirective.replacing(member.value.range, in: text, with: literal) }
        return HeldDirective.appending(keyword, raw: literal, to: node, in: text)
    }

    /// The field's schema in the text's root `properties`; nil when the text isn't a JSON object or it has no such field object.
    private static func fieldNode(_ field: String, in text: String) -> JSONNode? {
        guard let root = try? JSONReader.read(text), root.isObject, let node = root["properties"]?[field], node.isObject else { return nil }
        return node
    }

    // MARK: A schema written whole

    /// The draft each field says, whatever it is.
    private static func drafts(in text: String) -> [String: SchemaValue] {
        guard text.contains(draftKeyword), let root = try? JSONReader.read(text), let fields = root["properties"]?.members else { return [:] }
        return Dictionary(fields.compactMap { field in
            mayDraft(field.key) ? field.value[draftKeyword].map { (field.key, SchemaValue($0)) } : nil
        }, uniquingKeysWith: { _, last in last })
    }

    /// Whether a field of the schema says a draft.
    static func saysDraft(_ root: JSONNode) -> Bool {
        root["properties"]?.members?.contains { mayDraft($0.key) && $0.value[draftKeyword] != nil } ?? false
    }

    /// Whether a member's draft is one a model would be sent: a field's, and the title's, which the words say. What colors a type is held aside whole.
    private static func mayDraft(_ key: String) -> Bool { SchemaDirectives.isField(key) || SchemaDirectives.name(key) == SchemaDirectives.title }

    /// `text` without its fields' drafts: what a model is sent.
    static func withoutDrafts(_ text: String) -> String {
        drafts(in: text).keys.sorted().reduce(text) { setting(draftKeyword, to: nil, ofField: $1, in: $0) ?? $0 }
    }

    /// A field of a schema's `properties` without its draft.
    static func withoutDraft(_ field: JSONMember) -> JSONMember {
        guard field.value[draftKeyword] != nil, let members = field.value.members else { return field }
        return JSONMember(key: field.key, keyRange: field.keyRange, value: JSONNode(.object(members.filter { $0.key != draftKeyword }), range: field.value.range))
    }

    /// Whether a field's schema says in itself that it holds one value, as completion asks before it offers the formula's keyword: a
    /// choice, or text, a number or yes or no by its `type`.
    private static func holdsOneValue(_ field: JSONNode) -> Bool {
        field["enum"] != nil || ["string", "number", "integer", "boolean"].contains(field["type"]?.string)
    }

    /// `written`, a schema written whole in place of `held`, with what `held` keeps of its formulas aside: the draft of each field
    /// that holds one value and says no draft, and the names of the fields that still say a formula alone (a field that says
    /// none, or is gone, would give its names to the next formula written in it).
    static func settled(_ written: String, from held: String, sayingNames: Bool) -> String {
        var text = written
        for (field, draft) in drafts(in: held).sorted(by: { $0.key < $1.key }) {
            guard let draft = draft.string, let node = fieldNode(field, in: text), node[draftKeyword] == nil, holdsOneValue(node) else { continue }
            text = setting(draftKeyword, to: draft, ofField: field, in: text) ?? text
        }
        guard !sayingNames, text.contains(self.held.key), let root = try? JSONReader.read(text), root.isObject else { return text }
        let entries = entries(in: root)
        let kept = entries.filter { !isBlank(root["properties"]?[$0.field]?[keyword]?.string ?? "") }
        return kept.count == entries.count ? text : self.text(text, settingNames: kept) ?? text
    }

    /// The schema without the field's entry in the directive (the directive goes with its last): a field taken out of a type
    /// takes its names with it.
    static func dropping(field: String, from root: SchemaValue) -> SchemaValue {
        guard var members = root.members, let properties = members.firstIndex(where: { $0.key == "properties" }),
              var fields = members[properties].value.members, let place = fields.firstIndex(where: { $0.key == held.key }),
              var directive = fields[place].value.members, let constant = directive.firstIndex(where: { $0.key == HeldDirective.keyword }),
              var entries = directive[constant].value.members, entries.contains(where: { $0.key == field }) else { return root }
        entries.removeAll { $0.key == field }
        if entries.isEmpty {
            fields.remove(at: place)
        } else {
            directive[constant].value = .object(entries)
            fields[place].value = .object(directive)
        }
        members[properties].value = .object(fields)
        return .object(members)
    }
}
