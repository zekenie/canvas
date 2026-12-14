import Adornments
import AppKit
import Canvas
import Draw
import LineRows
import Mentions
import Palette
import TextEditing
import Types

// A type a row of the kit names (an endpoint's body and responses, what a class's method takes and gives back) is the app's own, a
// type note: a `TypeRef`, the words as typed and the note they name once one matches. The name is what's left of the words without
// what wraps it (`Refund[]`, `Promise<Refund>`: `TypeWords`). Here is what those words bind to (the run a line carries, else a type
// of that name nearest the shape), how they look (the type's live name in its color's pill), what a line offers where a type goes
// (the file's types, and "New type X" last, an action), and the note it makes: in one step with the words that name it, beside the
// types the shape names already (else beside the shape), put down settled, so the caret stays where it is. Naming a type makes a
// pill, never an arrow (decided 24).

@MainActor
enum RowTypes {
    /// The type note the words at `range` name: what the run of their name stands for, where the line carries one that is a type;
    /// else the type called so nearest `shape` (on its board, else anywhere in the file). Nil without Types, or where none is
    /// called so.
    static func bound(_ words: String, at range: NSRange, in line: LineText, near shape: ShapeID, _ editor: CanvasEditor) -> ShapeID? {
        guard let types = editor.types, !words.isEmpty else { return nil }
        let name = Self.name(in: words)
        if let target = line.reference(at: NSRange(location: range.location + name.location, length: name.length)) ?? line.reference(at: range), types.isType(target.shape) {
            return target.shape
        }
        return named(words, near: shape, editor)
    }

    /// The type `words` name nearest `shape`: on its board, else the first of the file's in a fixed order.
    static func named(_ words: String, near shape: ShapeID, _ editor: CanvasEditor) -> ShapeID? {
        guard let types = editor.types else { return nil }
        let found = called(words, in: types)
        guard !found.isEmpty else { return nil }
        let board = editor.file.board(containing: shape)
        return found.first { editor.file.board(containing: $0) == board } ?? found.min { $0.description < $1.description }
    }

    /// The types `words` name: those called so as they stand (`Why?`), else by the name in them (the Refund of `Refund[]`).
    private static func called(_ words: String, in types: TypeIndex) -> [ShapeID] {
        let exact = types.types(named: words), name = name(of: words)
        return exact.isEmpty && name != words ? types.types(named: name) : exact
    }

    /// Where the name is in a type's words, and the name: kept, as a frame asks it of every row in view whose type no note is bound to.
    static func name(in words: String) -> NSRange {
        if let kept = names[words] { return kept }
        if names.count >= RowText.capacity { names.removeAll(keepingCapacity: true) }
        let name = TypeWords.name(in: words)
        names[words] = name
        return name
    }
    private static var names: [String: NSRange] = [:]
    static func name(of words: String) -> String {
        let name = name(in: words)
        return name.length == (words as NSString).length ? words : (words as NSString).substring(with: name)
    }

    /// How a type's words look in a line: in the type's pill (its color faint behind its name, in its ink) once they name one,
    /// else a dashed grey pill. `onPaper`: on the kit's paper, light in both appearances (else a card's bubble, which follows it).
    static func look(of shape: ShapeID?, _ editor: CanvasEditor, onPaper: Bool) -> LineLook {
        guard let shape, let types = editor.types, types.isType(shape) else {
            return .dashedPill(onPaper ? NSColor(KitStyle.secondaryInk) : .secondaryLabelColor, ink: onPaper ? NSColor(KitStyle.secondaryInk) : .secondaryLabelColor)
        }
        let tint = TypeChips.tint(of: shape, in: types, onPaper: onPaper)
        return .pill(tint.color.withAlphaComponent(RowStyle.pillFill), ink: tint.ink)
    }

    /// The type note a ref stands for: the one it holds, while it is a type; else, where its words were written before any type of
    /// that name was made (or made by another route since), or the one it held is no type now (deleted and made again, or the ref
    /// copied from another file), the type called so, the same one wherever it's asked (the first by id).
    static func resolved(_ ref: TypeRef, types: TypeIndex?) -> ShapeID? {
        if let shape = ref.shape, types?.isType(shape) != false { return shape }
        guard let types, !ref.words.isEmpty else { return nil }
        return called(ref.words, in: types).min { $0.description < $1.description }
    }

    /// A type's pill at rest, on the paper: its name now in its color, with what its words wrap it in (`Refund[]`), or the words in a
    /// dashed pill while they name none.
    static func pill(_ ref: TypeRef, types: TypeIndex?) -> AdornmentLabel {
        let shape = resolved(ref, types: types)
        guard let shape, let types, types.isType(shape), name(in: ref.words).length != (ref.words as NSString).length else {
            return TypeChips.label(forType: shape, named: ref.words, in: types, onPaper: true)
        }
        return AdornmentLabel(printed(ref, types: types)).tinted(TypeChips.tint(of: shape, in: types, onPaper: true))
    }

    /// A type's ink on the paper, as the kit's row text keys a color: its RGB as a hex number. What a name among grey words is in (an
    /// argument's type). Kept per look, as a frame asks it of every row in view.
    static func inkHex(of type: ShapeID, in types: TypeIndex) -> UInt32 {
        let ink = types.look(of: type).swatch.ink.light
        if let kept = inks[ink] { return kept }
        if inks.count >= RowText.capacity { inks.removeAll(keepingCapacity: true) }
        let hex = UInt32(ink.hexString.dropFirst(), radix: 16) ?? 0
        inks[ink] = hex
        return hex
    }
    private static var inks: [RGB: UInt32] = [:]

    /// The type note a script's type names by its words (`canvas draw`'s `endpoints:` and `methods:`), nil where none is called so (a type
    /// of the language's own). A name two type notes answer to is refused, as any ambiguous name is.
    static func drawn(_ words: String, _ context: DrawTextContext) throws(DrawError) -> ShapeID? {
        let name = name(of: words)
        for called in name == words ? [words] : [words, name] where !called.isEmpty {
            do throws(DrawError) {
                // A type is a note that holds a schema: one the same script draws with `schema:` is one, though its record has none
                // yet and the file's index hasn't heard of it.
                return try context.shape(called: called, admitting: { record, writing in
                    record[TypeSchemaProperty.self] != nil || writing.contains(TypeSchemaProperty.key.rawValue) ? nil : "which isn't a type"
                }).id
            } catch {
                if error.reason == RowStyle.ambiguousReason { throw error }
            }
        }
        return nil
    }

    /// A type's words as they're written now: where they name one, by its name now; else as they are.
    static func printed(_ ref: TypeRef, _ editor: CanvasEditor) -> String { printed(ref, types: editor.types) }
    static func printed(_ ref: TypeRef, types: TypeIndex?) -> String {
        guard let types, let shape = resolved(ref, types: types), types.isType(shape), let name = types.name(of: shape), name != ref.words else { return ref.words }
        return TypeWords.renaming(ref.words, to: name)
    }

    /// What fits where a type goes, `typed` so far over `range`: the file's types (each in its color's chip, its board said when it's
    /// on another, lit while highlighted), then, while what's typed names none, "New type X", an action that makes it. `making` says
    /// when that action is offered and when Return does it.
    static func offers(_ typed: String, range: NSRange, quoting: Bool = false, stems: [String] = [], making: Making = .always, _ context: LineContext) -> LineOffers? {
        let editor = context.editor
        guard let types = editor.types else { return nil }
        let named = Self.named(by: context.shape, editor, types)
        let board = editor.file.board(containing: context.shape)
        var items: [LineOffer] = []
        var names: Set<String> = []
        let sorted = types.types.compactMap { id in types.name(of: id).map { (id: id, name: $0) } }
            .sorted { a, b in
                let near = (editor.file.board(containing: a.id) == board, editor.file.board(containing: b.id) == board)
                if near.0 != near.1 { return near.0 }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        for type in sorted where names.insert(type.name).inserted {
            let elsewhere = editor.file.board(containing: type.id) != board
            let detail = elsewhere ? editor.mentions?.boardName(ofShape: type.id) ?? "" : ""
            // What the shape names already, or what its path speaks of, is likelier than the rest.
            let lowered = type.name.lowercased()
            let likely = named.contains(type.id) || stems.contains { lowered.contains($0) }
            items.append(LineOffer(CaretCompletion(label: type.name, detail: detail, insert: quoting ? EndpointGrammar.written(type.name) : type.name,
                                                   isRelevant: likely, chip: TypeChips.tint(of: type.id, in: types).color),
                                   light: PartAddress(type.id)))
        }
        let name = typed.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !names.contains(name), making == .always || TypeWords.looksLikeTheirs(name) {
            let shape = context.shape
            // Last, and highlighted while no type is called so or starts so (E3: "nothing else is called so"): a type a path's stem
            // ranks first (NewRefund for `refunds`) never takes Return from the one being named.
            let lowered = name.lowercased()
            let isDefault = making == .always && !names.contains { $0.lowercased().hasPrefix(lowered) }
            items.append(.action(RowStyle.newTypeOffer(name), LineAction(step: RowStyle.newTypeStep) { context in
                make(named: name, for: shape, row: context.row, in: context.editor).map { PartAddress($0) }
            }, isDefault: isDefault))
        }
        return items.isEmpty ? nil : LineOffers(range: range, query: typed, items: items)
    }

    /// When "New type X" is offered.
    enum Making {
        /// Wherever words name no type, and Return does it: where only type notes go (an endpoint's body).
        case always
        /// For a name that looks like one of theirs, and never by Return alone: where most words are the language's own types
        /// (a method's `→ Integer`).
        case whenAsked
    }

    /// The types a shape's rows name, each with its row, in order: an API's bodies and responses, a class's arguments and returns.
    static func refs(of record: AnyShapeRecord?) -> [(row: PartID, ref: TypeRef)] {
        guard let record else { return [] }
        func refs(of endpoint: Endpoint) -> [(row: PartID, ref: TypeRef)] {
            ([endpoint.body] + endpoint.responses.map(\.type)).compactMap { $0.map { (endpoint.id, $0) } }
        }
        if let api = record.typed(as: API.self) { return api.props.endpoints.compactMap(\.endpoint).flatMap(refs(of:)) }
        if let alone = record.typed(as: StandaloneEndpoint.self) { return refs(of: alone.props.endpoint) }
        guard let code = record.typed(as: CodeClass.self) else { return [] }
        return code.props.methods.flatMap { method in
            ((method.arguments ?? []).map(\.type) + [method.returns]).compactMap { $0.map { (method.id, $0) } }
        }
    }

    /// The types a shape names already, as it holds them now.
    static func named(by shape: ShapeID, _ editor: CanvasEditor, _ types: TypeIndex) -> Set<ShapeID> {
        Set(refs(of: editor.document[shape]).compactMap { resolved($0.ref, types: types) })
    }

    /// A type note called `name`, made for `shape`: beside the types it names already that are on the board shown (else beside
    /// it), made an instance of nothing and edited by no one (put down settled), in Types' step, "New Type", which the
    /// words that name it then join; where the view has no clear spot left, at the spot whose pan into view keeps what the person
    /// works with in view and revealed by the least pan with the shape and the types the line of `row` names kept in view where
    /// they all fit, else the shape (UX walk 5 apis-5-1: NewRefund, which the line names, stays in view as Refund is made). Nil
    /// where none could be made.
    static func make(named name: String, for shape: ShapeID, row: PartID? = nil, in editor: CanvasEditor) -> ShapeID? {
        let board = editor.board
        var named: [ShapeID] = [], line: [ShapeID] = []
        if let types = editor.types {
            for entry in refs(of: editor.document[shape]) {
                guard let type = entry.ref.shape, types.isType(type), editor.file.board(containing: type) == board else { continue }
                if !named.contains(type) { named.append(type) }
                if entry.row == row, !line.contains(type) { line.append(type) }
            }
        }
        return editor.newType(named: name, besides: named.isEmpty ? [shape] : named, givingType: false, editing: false, keeping: [shape] + line)
    }
}

/// Words as typed, one line (a name, a summary, a parameter's type, a scope): `code` for code.
struct WordsGrammar: LineGrammar {
    var code = false

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<String> {
        let text = line.string.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return LineReading(row: nil) }
        return LineReading(row: text, spans: code ? ColumnGrammar.placedWords(of: line.string).map { LineSpan($0.range, .code) } : [])
    }

    func print(_ text: String, in context: LineContext) -> LineText { LineText(text) }

    func spoken(_ text: String, in context: LineContext) -> String { text }
}
