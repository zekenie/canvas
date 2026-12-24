import AppKit
import Canvas
import Connections
import LineRows
import Palette
import TextEditing
import Types

// A class's methods written as lines (LineRows): `create(order, amount: Int) → Refund`, one line a method. As a line reads: the name
// in ink, the brackets and what's in them grey, a type that names a type note in its ink (an argument's) or its pill (what it gives
// back). What fits at the caret: after a colon in the brackets and after the arrow, the file's types, and "New type X" for a name that
// looks like one of the person's own. Return never makes one by itself, since most types a method names are the language's. A commit
// joins the line onto the method, so its summary, which only the card shows, stays.

/// A method as a line reads.
struct MethodLineGrammar: LineGrammar {
    typealias Row = ClassMethod

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<ClassMethod> {
        let scan = MethodGrammar.scan(line.string, id: id)
        guard var method = scan.method else { return LineReading(row: nil) }
        let editor = context.editor
        var spans: [LineSpan] = []
        // The arguments that have a type, in order: each type's run is one of them.
        var typed = (method.arguments ?? []).indices.filter { method.arguments?[$0].type != nil }[...]
        for word in scan.words {
            switch word.role {
            case .name: spans.append(LineSpan(word.range, .code))
            case .mark, .argument, .unread, .arrow: spans.append(LineSpan(word.range, .keyword))
            case .argumentType, .returns:
                let note = RowTypes.bound(word.text, at: word.range, in: line, near: context.shape, editor)
                if word.role == .returns { method.returns?.shape = note } else if let at = typed.popFirst() { method.arguments?[at].type?.shape = note }
                guard let note, let types = editor.types else {
                    spans.append(LineSpan(word.range, .keyword))
                    continue
                }
                let name = RowTypes.name(in: word.text)
                let range = NSRange(location: word.range.location + name.location, length: name.length)
                // What wraps the name stays grey round it.
                if range.location > word.range.location { spans.append(LineSpan(NSRange(location: word.range.location, length: name.location), .keyword)) }
                spans.append(LineSpan(range, word.role == .returns ? RowTypes.look(of: note, editor, onPaper: true) : .tinted(NSColor(RowTypes.typeLook(of: note, in: types).swatch.ink.light))))
                if NSMaxRange(range) < NSMaxRange(word.range) {
                    spans.append(LineSpan(NSRange(location: NSMaxRange(range), length: NSMaxRange(word.range) - NSMaxRange(range)), .keyword))
                }
            }
        }
        return LineReading(row: method, spans: spans)
    }

    /// The line a method is printed as: a type it takes or gives back as it's called now, standing for it.
    func print(_ method: ClassMethod, in context: LineContext) -> LineText {
        let editor = context.editor
        var now = method, notes: [ShapeID?] = []
        func written(_ type: TypeRef) -> TypeRef {
            notes.append(RowTypes.resolved(type, types: editor.types).flatMap { editor.types?.isType($0) == true ? $0 : nil })
            return TypeRef(RowTypes.printed(type, editor), shape: type.shape)
        }
        now.arguments = now.arguments?.map { argument in
            guard let type = argument.type, !type.words.isEmpty else { return argument }
            return MethodArgument(argument.name, type: written(type))
        }
        if let type = now.returns, !type.words.isEmpty { now.returns = written(type) }
        let string = MethodGrammar.print(now)
        // Each type's run stands for the note it names, by the place it's printed at: the arguments' in order, then the return's.
        let runs = MethodGrammar.scan(string).words.filter { $0.role == .argumentType || $0.role == .returns }
        let references = runs.count == notes.count ? zip(runs, notes).compactMap { run, note in
            note.map { LineReference(range: NSRange(location: run.range.location + RowTypes.name(in: run.text).location, length: RowTypes.name(in: run.text).length), target: PartAddress($0)) }
        } : []
        return LineText(string, references: references)
    }

    /// The file's types, where one goes: in one being typed, the run of it the caret is in (`Ref` in `Promise<Ref`); after the arrow or
    /// a colon and a space with nothing typed yet, all of them.
    func offers(at caret: Int, in line: LineText, reading: LineReading<ClassMethod>, context: LineContext) -> LineOffers? {
        let words = MethodGrammar.scan(line.string).words, text = line.string as NSString
        if let word = words.first(where: { ($0.role == .argumentType || $0.role == .returns) && caret >= $0.range.location && caret <= NSMaxRange($0.range) }) {
            let run = TypeWords.run(at: caret - word.range.location, in: word.text)
            let range = NSRange(location: word.range.location + run.location, length: run.length)
            let typed = text.substring(with: NSRange(location: range.location, length: max(0, caret - range.location)))
            return RowTypes.offers(typed, range: range, making: .whenAsked, context)
        }
        // Nothing typed there yet: a space after what a type follows, and no word after the caret.
        guard caret > 0, text.character(at: caret - 1) == 0x20, let before = text.substring(to: caret).last(where: { !$0.isWhitespace }),
              caret == text.length || !(Unicode.Scalar(text.character(at: caret)).map { CharacterSet.alphanumerics.contains($0) } ?? true) else { return nil }
        let isOpen = words.contains { $0.role == .mark && $0.text == "(" && $0.range.location < caret }
        guard String(before) == MethodGrammar.arrow || before == ":" && isOpen else { return nil }
        return RowTypes.offers("", range: NSRange(location: caret, length: 0), making: .whenAsked, context)
    }

    var substitutions: [LineSubstitution] { [LineSubstitution(ColumnGrammar.typedArrow, becomes: MethodGrammar.arrow)] }

    /// "create, takes order, amount, returns Refund".
    func spoken(_ method: ClassMethod, in context: LineContext) -> String {
        let takes = (method.arguments ?? []).map(\.name).joined(separator: ", ")
        return [method.name, takes.isEmpty ? "" : "takes \(takes)", method.returns.map { "returns \(RowTypes.printed($0, context.editor))" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A class written as lines: its methods, their grammar, its steps, and a method's card.
struct ClassLines: DiffedLines {
    typealias Props = CodeClass
    typealias Row = ClassMethod

    var noun: LineNoun { LineNoun("method") }
    var style: LineStyle { MethodLooks.line }
    func rows(of props: CodeClass) -> [ClassMethod] { props.methods }
    func setRows(_ rows: [ClassMethod], in props: inout CodeClass) { props.methods = rows }
    func id(of row: ClassMethod) -> PartID { row.id }
    func role(of row: ClassMethod) -> LineRole { MethodLooks.method }
    func roleOfNewRow(at index: Int, in props: CodeClass) -> LineRole { MethodLooks.method }
    func grammar(for role: LineRole) -> any LineGrammar<ClassMethod> { DiffGrammar(MethodLineGrammar()) }
    func names(of rows: [ClassMethod]) -> [String] { rows.map(\.name) }
    func lineRect(_ line: Int, in frame: CGRect) -> CGRect { ClassRows.rowRect(line, in: frame) }
    /// A connection to the class as a whole comes in at its strip, never at a method.
    var hasOwnLine: Bool { true }
    var firstRowPlaceholder: String? { ClassStyle.firstMethod }
    var showsCardChevron: Bool { true }

    func renaming(_ row: ClassMethod, to id: PartID) -> ClassMethod {
        var row = row
        row.id = id
        return row
    }

    /// What its line doesn't say stays: its summary, and what it was.
    func merged(_ read: ClassMethod, onto held: ClassMethod) -> ClassMethod {
        var read = read
        read.id = held.id
        read.summary = held.summary
        read.was = read.was ?? held.was
        return read.marked(read.diff)
    }

    func applying(_ change: LineChange<ClassMethod>, to rows: inout [ClassMethod]) -> Bool { applyingPlainly(keepingWas(change, in: rows), to: &rows) }

    /// What a fold keeps (⌃⌘↑): the methods an arrow is at, so a folded class shows the way through it. With none, its first two.
    func marked(_ shape: ShapeRecord<CodeClass>, in reading: LayoutReading) -> Set<PartID> {
        reading.service(RowArrows.self)?.rows(of: shape.id, in: reading) ?? []
    }

    /// Methods taken out are a class of their own, as wide, its name typed at once.
    var takeOutEditsTitle: Bool { true }

    /// Add Method, Paste Methods, Mark as Added (its mark alone changed), Rename Method (its name alone), Change Method, Delete Method
    /// (Methods), Move Method.
    func stepName(of change: LineChange<ClassMethod>) -> String {
        switch change {
        case .add(let rows, _): rows.count == 1 ? ClassStyle.addMethodStep : ClassStyle.pasteMethodsStep
        case .change(let from, let to): markStep(from, to) ?? (Self.onlyName(from, to) ? ClassStyle.renameMethodStep : ClassStyle.changeMethodStep)
        case .delete(let rows): rows.count == 1 ? ClassStyle.deleteMethodStep : ClassStyle.deleteMethodsStep
        case .move: ClassStyle.moveMethodStep
        }
    }

    /// Whether `now` says what `was` did but for its name (by their words: a type named all along may be found only now).
    private static func onlyName(_ was: ClassMethod, _ now: ClassMethod) -> Bool {
        var changed = was
        changed.name = now.name
        return was.name != now.name && MethodGrammar.print(changed) == MethodGrammar.print(now)
    }

    /// A method's card (⌘↓, or the "›" on its row): what it does, in a line, what is to become of it, and what it writes, reads and calls, a line each, each its
    /// arrow.
    func card(of row: ClassMethod, in context: LineContext) -> LineCard<ClassMethod>? {
        LineCard(header: LineCardHeader(name: row.name), lines: [
            .field(RowStyle.summaryLine, grammar: WordsGrammar(), get: { row, _ in row.summary.isEmpty ? nil : row.summary }, set: { row, value, _ in row.summary = value ?? "" }),
        ] + markLines + [
            .list(RowStyle.connectionsLine, grammar: RowLinkGrammar(),
                  get: { row, context in RowLinks.shown(row.id, of: context.shape, in: context.editor) },
                  writing: { links, unread, row, context in RowLinks.write(links, unreadLines: unread, for: row.id, of: context.shape, in: context.editor) }),
        ], width: RowStyle.cardWidth)
    }
}

/// How a class's lines look while typed: code, as at rest, so nothing moves as editing starts.
@MainActor
enum MethodLooks {
    static let method: LineRole = "method"
    static let line = LineStyle(font: KitStyle.codeFont, codeFont: KitStyle.codeFont, ink: NSColor(KitStyle.ink), secondaryInk: NSColor(KitStyle.secondaryInk),
                                textInset: ClassStyle.inset, trailingInset: KitStyle.trailingInset, gutterMiddle: ClassStyle.inset / 2, markSize: KitStyle.markSize)
        .signed
}

/// The kit's method grammar, for what reads a line as typing does (a test's corpus).
@MainActor
public enum EngineeringClassLines {
    public static var methods: any LineGrammar<ClassMethod> { DiffGrammar(MethodLineGrammar()) }
}
