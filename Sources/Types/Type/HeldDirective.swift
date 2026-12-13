import Canvas

/// A member of a type's schema that is held aside from what the type says of its fields: `"$name": {"const": <a
/// literal>}` in the root's `properties`, beside `$title` (`SchemaDirectives`: no field, no row, nothing a note of the
/// type holds). Types holds two, each kept saying what a value of the type's shape says by a rule `canBeType()` gives
/// the kind: `$color`, the type's color (`TypeColorDirective`), and `$autofill`, whether its notes fill their fields
/// from their words (`TypeAutofillDirective`); another plugin gives more (`registrar.typeDirective`: LanguageRules'
/// `$rules`). What they share is `HeldDirectives`'. The edits here keep the rest of the text as typed.
public struct HeldDirective: Sendable {
    /// The member's key in the root's `properties`: `$color`.
    public let key: String
    /// The member's one keyword: what it says.
    public static let keyword = "const"

    /// The directive `$name`: a plugin that holds one (`registrar.typeDirective(name)`) writes it through this.
    public init(name: String) { key = "$" + name }

    /// The member, as the root says it (the last of the last `properties`, as JSON is read); nil for none.
    func member(in root: JSONNode) -> JSONNode? { root["properties"]?[key] }

    /// The member's `const`, as written (the last of the last `properties`, as JSON is read): the JSON a plugin that holds the
    /// directive reads its own value from; nil for a text that isn't a JSON object, a schema without the member, or a member
    /// with no `const`.
    public func constant(in text: String) -> String? {
        guard text.contains(key), let root = try? JSONReader.read(text), root.isObject,
              let value = member(in: root)?.members?.last(where: { $0.key == Self.keyword })?.value else { return nil }
        return Self.slice(value.range, of: text)
    }

    /// `text` with the member's `const` saying `literal` (JSON, as written), or without the member for nil, the rest of
    /// the text as typed: how a plugin writes the directive it holds. Nil when the text isn't a JSON object or its
    /// `properties` isn't one.
    public func text(_ text: String, setting literal: String?) -> String? {
        guard let literal else { return removed(from: text) }
        return self.text(text, saying: literal, isSaid: { _ in false })
    }

    /// `text` with the member saying `literal` (JSON, as written): the `const` of the member replaced (its
    /// value made `{"const": …}` if it was something else; the text itself where `isSaid` holds of the `const`
    /// it has), else the member put in first in the root's `properties` (and a `properties` put in the root,
    /// first, if it has none). Nil when the text isn't a JSON object or its `properties` isn't one.
    func text(_ text: String, saying literal: String, isSaid: (JSONNode) -> Bool) -> String? {
        guard let root = try? JSONReader.read(text), root.isObject else { return nil }
        if let constant = member(in: root)?.members?.last(where: { $0.key == Self.keyword })?.value {
            return isSaid(constant) ? text : Self.replacing(constant.range, in: text, with: literal)
        }
        // A member that says something else (a formula) keeps it, and gains the constant.
        if let member = member(in: root), member.isObject, member.members?.isEmpty == false {
            return Self.appending(Self.keyword, raw: literal, to: member, in: text)
        }
        return setting(raw: "{\"\(Self.keyword)\": \(literal)}", in: text)
    }

    /// `written` with the member `held` has, as `held` writes it, when `written` has none. `written` as it is
    /// when it has the member, when either isn't a JSON object, or `held` has none.
    func carried(from held: String?, into written: String) -> String {
        guard let held, held.contains(key), let new = try? JSONReader.read(written), new.isObject,
              let old = try? JSONReader.read(held), let value = member(in: old) else { return written }
        guard let now = member(in: new) else { return setting(raw: Self.slice(value.range, of: held), in: written) ?? written }
        return carryingFormula(of: value, from: held, into: now, in: written)
    }

    /// `written` where the member it says gains the formula and the draft the held one has, if it says none of its own: a type given a
    /// color by a script that says no formula keeps the one it had.
    private func carryingFormula(of held: JSONNode, from text: String, into member: JSONNode, in written: String) -> String {
        guard member.isObject, let members = held.members else { return written }
        var result = written, now = member
        for keyword in [TypeFormulaBook.keyword, TypeFormulaBook.draftKeyword] {
            guard now.members?.contains(where: { $0.key == keyword }) != true, let kept = members.last(where: { $0.key == keyword }) else { continue }
            result = Self.appending(keyword, raw: Self.slice(kept.value.range, of: text), to: now, in: result)
            guard let root = try? JSONReader.read(result), let next = self.member(in: root) else { break }
            now = next
        }
        return result
    }

    /// `text` without the `const` of each such member, and without the member where nothing else is in it or it is no object: what takes a
    /// value away and leaves what else the member says (a formula). Nil when the text isn't a JSON object.
    func clearing(_ text: String) -> String? {
        var text = text
        // One a pass, the last first: a schema holds one, and rarely two.
        while true {
            guard let root = try? JSONReader.read(text), root.isObject else { return nil }
            guard let properties = root["properties"], let members = properties.members, let place = members.lastIndex(where: { member in
                guard member.key == key else { return false }
                return member.value.members.map { $0.isEmpty || $0.contains { $0.key == Self.keyword } } ?? true
            }) else { return text }
            let member = members[place].value, said = member.members ?? []
            if said.contains(where: { $0.key != Self.keyword }), let constant = said.lastIndex(where: { $0.key == Self.keyword }) {
                text = Self.removing(member: constant, of: member, in: text)
            } else {
                text = Self.removing(member: place, of: properties, in: text)
            }
        }
    }

    /// `text` without the member.
    func stripped(_ text: String) -> String {
        guard text.contains(key) else { return text }
        return removed(from: text) ?? text
    }

    /// `text` with the member there, empty where it was none: what a keyword is written into. Nil when the text isn't a JSON object
    /// or its `properties` isn't one.
    func ensured(in text: String) -> String? { setting(raw: "{}", in: text) }

    /// `text` with `raw` as the member's value: in place of the one it has, else put in.
    private func setting(raw: String, in text: String) -> String? {
        guard let root = try? JSONReader.read(text), root.isObject else { return nil }
        guard let properties = root.members?.last(where: { $0.key == "properties" })?.value else {
            return Self.inserting("\"properties\": {\"\(key)\": \(raw)}", into: root, in: text)
        }
        guard let members = properties.members else { return nil }
        if let member = members.last(where: { $0.key == key }) { return Self.replacing(member.value.range, in: text, with: raw) }
        return Self.inserting("\"\(key)\": \(raw)", into: properties, in: text)
    }

    /// `text` without its root `properties`' members of this key, each with its comma and the space
    /// before the next member's key; the text itself when there are none, nil when it isn't a JSON
    /// object.
    func removed(from text: String) -> String? {
        var text = text
        // One a pass, the last first: a schema holds one, and rarely two.
        while true {
            guard let root = try? JSONReader.read(text), root.isObject else { return nil }
            guard let properties = root["properties"], let members = properties.members,
                  let i = members.lastIndex(where: { $0.key == key }) else { return text }
            text = Self.removing(member: i, of: properties, in: text)
        }
    }

    // MARK: Text

    /// `text` without the `index`th member of `object`, with its comma and the space before the next member's key (or, for
    /// the last, the comma and the space before its own), and nothing left between the braces of an object it was the only
    /// member of.
    static func removing(member index: Int, of object: JSONNode, in text: String) -> String {
        guard let members = object.members, members.indices.contains(index) else { return text }
        let member = members[index]
        if index + 1 < members.count {
            return replacing(member.keyRange.lowerBound..<members[index + 1].keyRange.lowerBound, in: text, with: "")
        } else if index > 0 {
            return replacing(members[index - 1].value.range.upperBound..<member.value.range.upperBound, in: text, with: "")
        }
        return replacing(object.range.lowerBound + 1..<object.range.upperBound - 1, in: text, with: "")
    }

    /// `text` with the member `key` saying `raw` (JSON, as written) after the last member of `object`: on a line of its own when
    /// the members are, parted and spaced after its key as the last is. In an empty object, as `inserting` has it.
    static func appending(_ key: String, raw: String, to object: JSONNode, in text: String) -> String {
        let name = JSONReader.literal(key)
        guard let members = object.members, let last = members.last else {
            return inserting("\(name): \(raw)", into: object, in: text)
        }
        let utf8 = Array(text.utf8)
        func slice(_ range: Range<Int>) -> String { String(decoding: utf8[range], as: UTF8.self) }
        let colon = slice(last.keyRange.upperBound..<last.value.range.lowerBound)
        let lead = slice(object.range.lowerBound + 1..<last.keyRange.lowerBound)
        // A single member says nothing of how members are parted: a line of their own where it is on one, else as it spaces its colon.
        let before = members.count > 1
            ? slice(members[members.count - 2].value.range.upperBound..<last.keyRange.lowerBound)
            : lead.contains("\n") ? "," + lead : colon.contains(" ") ? ", " : ","
        return replacing(last.value.range.upperBound..<last.value.range.upperBound, in: text, with: before + name + colon + raw)
    }

    /// `text` with `member` first in `object`, on the line its first member is on and indented as that
    /// is (after it with a space where that member has one after its colon, and none in a compact
    /// text), or, in an empty one, on a line of its own one step in from the object's line when the
    /// text has lines, else inside the braces.
    static func inserting(_ member: String, into object: JSONNode, in text: String) -> String {
        let utf8 = Array(text.utf8)
        let inside = object.range.lowerBound + 1..<object.range.upperBound - 1
        guard let first = object.members?.first else {
            guard utf8.contains(UInt8(ascii: "\n")) else { return replacing(inside, in: text, with: member) }
            let outer = indentation(ofLineAt: object.range.lowerBound, in: utf8)
            return replacing(inside, in: text, with: "\n\(outer)\(step(in: utf8))\(member)\n\(outer)")
        }
        var space = String(decoding: utf8[inside.lowerBound..<first.keyRange.lowerBound], as: UTF8.self)
        if space.isEmpty, utf8[first.keyRange.upperBound..<first.value.range.lowerBound].contains(UInt8(ascii: " ")) { space = " " }
        return replacing(first.keyRange.lowerBound..<first.keyRange.lowerBound, in: text, with: "\(member),\(space)")
    }

    static func replacing(_ range: Range<Int>, in text: String, with new: String) -> String {
        let utf8 = Array(text.utf8)
        return String(decoding: utf8[..<range.lowerBound], as: UTF8.self) + new + String(decoding: utf8[range.upperBound...], as: UTF8.self)
    }

    private static func slice(_ range: Range<Int>, of text: String) -> String {
        String(decoding: Array(text.utf8)[range], as: UTF8.self)
    }

    /// The spaces and tabs a line starts with: the line `offset` is on.
    private static func indentation(ofLineAt offset: Int, in utf8: [UInt8]) -> String {
        var start = offset
        while start > 0, utf8[start - 1] != UInt8(ascii: "\n") { start -= 1 }
        var end = start
        while end < utf8.count, utf8[end] == UInt8(ascii: " ") || utf8[end] == UInt8(ascii: "\t") { end += 1 }
        return String(decoding: utf8[start..<end], as: UTF8.self)
    }

    /// One step of indentation, as the text's first indented line has it: two spaces in a text that
    /// has none.
    private static func step(in utf8: [UInt8]) -> String {
        var i = 0
        while i < utf8.count {
            if utf8[i] == UInt8(ascii: "\n") {
                var end = i + 1
                while end < utf8.count, utf8[end] == UInt8(ascii: " ") || utf8[end] == UInt8(ascii: "\t") { end += 1 }
                if end > i + 1 { return String(decoding: utf8[(i + 1)..<end], as: UTF8.self) }
            }
            i += 1
        }
        return "  "
    }
}

/// What the held directives share, being no field's: the model is never sent one, a schema written whole keeps those
/// of the one it replaces unless it says them, and a change to one alone says nothing of the type's fields (no revision
/// of the type moves, and its words aren't written again). Types' own two, then those the registry's plugins give, in
/// plugin order (`registry.heldDirectives`). Where a type's formulas are held (`$formulas`), so is what a field says of a formula
/// left half written (`TypeFormulaBook.draftKeyword`), which is no more the model's than the names are.
public struct HeldDirectives: Sendable {
    let all: [HeldDirective]

    /// Types' own: `$color` and `$autofill`.
    static let own = [TypeColorDirective.directive, TypeAutofillDirective.directive]

    /// Types' own and those named (without their `$`): what a registry holds is `registry.heldDirectives`.
    public init(adding names: [String] = []) {
        all = Self.own + names.map { HeldDirective(name: $0) }
    }

    /// Whether a root `properties` key is one of them.
    public func isHeld(_ key: String) -> Bool { all.contains { $0.key == key } }

    /// Whether a type's formulas are held.
    var holdsFormulas: Bool { isHeld(TypeFormulaBook.held.key) }

    /// `text` without them, as the model is sent a schema.
    public func stripped(_ text: String) -> String {
        let text = all.reduce(text) { $1.stripped($0) }
        return holdsFormulas ? TypeFormulaBook.withoutDrafts(text) : text
    }

    /// `written` with each that `held` has and `written` doesn't, as `held` writes it: a schema written whole
    /// (draw's `schema:`, the model's, words that are JSON) keeps the type's color, what its notes do and what
    /// other plugins keep there, unless it says them. Of its formulas it keeps what its fields still have a place for.
    public func carried(from held: String?, into written: String) -> String {
        let text = all.reduce(written) { $1.carried(from: held, into: $0) }
        guard let held, holdsFormulas else { return text }
        return TypeFormulaBook.settled(text, from: held, sayingNames: TypeFormulaBook.held.constant(in: written) != nil)
    }

    /// Whether two schemas' texts are the same but for them: what a type given another color, or told
    /// whether its notes fill, or given other rules, changes, which says nothing of its fields.
    public func sameButHeld(_ a: String, _ b: String) -> Bool {
        a == b || (holdsFormulas ? all.map(\.key) + [TypeFormulaBook.draftKeyword] : all.map(\.key)).contains { a.contains($0) || b.contains($0) }
            && stripped(a) == stripped(b)
    }

    /// Whether a schema's root holds none of them: what lets a text be sent as it is.
    func isAbsent(from root: JSONNode?) -> Bool {
        guard let root else { return true }
        return all.allSatisfy { $0.member(in: root) == nil } && !(holdsFormulas && TypeFormulaBook.saysDraft(root))
    }
}

/// The directives other plugins hold in a type's schema (`registrar.typeDirective`): each a name, held as Types holds
/// `$color` and `$autofill` (`HeldDirectives`). A name once; none of Types' own, nor `title`.
public enum TypeDirectives {}

extension TypeDirectives: KeyedExtensionPoint {
    public typealias Contribution = String
    public static var owner: PluginID { .types }
    public static func uniqueKeys(of name: String, for _: ShapeTarget) -> [AnyHashable] { [name] }
    public static func summary(of name: String, for _: ShapeTarget) -> String { "type directive $\(name)" }

    /// A name is a word (letters and digits, a letter first), and none Types says itself.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for name in registry.contributions(to: TypeDirectives.self).map(\.value) {
            guard let first = name.first, first.isLetter, name.allSatisfy({ $0.isLetter || $0.isNumber }) else {
                throw .invalid(point: "TypeDirectives", reason: "$\(name) isn't a word")
            }
            guard !["title", "color", "autofill"].contains(name) else { throw .invalid(point: "TypeDirectives", reason: "$\(name) is Types' own") }
        }
    }
}

extension PluginRegistrar {
    /// A member of every type's schema that is this plugin's, `"$name": {"const": …}` in the root's `properties`,
    /// held aside as `$color` is: the model that keeps a type's words and schema in step is never sent it, a schema
    /// written whole keeps it unless it says it, and a change to it alone is no change to the type's fields.
    ///
    ///     registrar.typeDirective("rules")
    public mutating func typeDirective(_ name: String) {
        contribute(name, to: TypeDirectives.self)
    }
}

extension Registry {
    /// Every directive held aside: Types' own, then those plugins give (`typeDirective`), in plugin order.
    public var heldDirectives: HeldDirectives {
        memo("Types.heldDirectives") { HeldDirectives(adding: contributions(to: TypeDirectives.self).map(\.value)) }
    }
}
