import Canvas
import Formulas
import Foundation
import Queries
import Topology

/// What a question holds, at most: past it the rest is said by how many are left out, or cut.
enum FormulaWordsLimits {
    /// The characters of the words.
    static let words = 1_000
    /// The characters of a title, and of a value in words.
    static let text = 100
    /// The values a shape answers to, and the rows its relationships give it.
    static let values = 60
    static let rows = 30
    /// The values of what a row leads to.
    static let farValues = 20
    /// The most shapes of a list whose titles are told, and whose values are looked at for what they are called.
    static let titled = 5
    static let looked = 40
}

/// Reads the editor for what a question tells the model (`FormulaWordsFacts`): the shape's names and what they come to on the sample,
/// what it leads to there and what that holds, and what the file's types say of themselves. On the main actor, at once; what its lists
/// hold has been worked out before (`held(by:on:in:)`), since that may take a while.
@MainActor
struct FormulaWordsReading {
    let names: FormulaNames
    let key: FormulaNamesKey
    let sample: ShapeID?
    let index: FormulaIndex
    let editor: CanvasEditor

    /// A name that leads to other shapes: a row, or what every shape has.
    struct List {
        let label: String
        /// The row; nil for what every shape has.
        let row: FormulaNames.Row?
    }

    /// What a list holds on the sample: its shapes, each once, and the arrows that led to them.
    struct Held {
        let shapes: [ShapeID]
        let arrows: [ShapeID]
    }

    // MARK: Lists

    /// The lists a formula can say by name: of two called alike the first is read, and a value so called comes before either. What every
    /// shape has is told only as it is on a sample.
    static func lists(of names: FormulaNames, on sample: ShapeID?, in index: FormulaIndex, of editor: CanvasEditor) -> [List] {
        var said = Set(names.values.map { $0.label.lowercased() })
        if let record = sample.flatMap({ editor.shape(inFile: $0) }) { said.formUnion(index.typedKeys(of: record).map { FormulaText.words(ofKey: $0).lowercased() }) }
        let rows = names.rows.filter { said.insert($0.label.lowercased()).inserted }.map { List(label: $0.label, row: $0) }
        guard sample != nil else { return rows }
        return rows + FormulaNames.everyShapesLists.filter { !said.contains($0) }.map { List(label: $0, row: nil) }
    }

    /// What each list holds on the sample, worked out by the engine off the main actor, all asked together; nil for one that can't be
    /// told (a list the shape's kind hasn't: `from`, of a note).
    static func held(by lists: [List], on sample: ShapeID?, in index: FormulaIndex) async -> [Held?] {
        guard let sample else { return lists.map { _ in nil } }
        let tasks = lists.map { list in
            Task { @MainActor () -> Held? in
                let working = await index.working(FormulaText("count(\(FormulaText.saying(list.label)))", order: .labelsFirst), on: sample)
                guard let read = working?.working?.reads.first else { return nil }
                return Held(shapes: read.items.compactMap(\.shape), arrows: read.arrows)
            }
        }
        return await withTaskCancellationHandler {
            var held: [Held?] = []
            for task in tasks { held.append(await task.value) }
            return held
        } onCancel: {
            for task in tasks { task.cancel() }
        }
    }

    // MARK: What the model is told

    func facts(words: String, filling slot: String, lists: [List], held: [Held?]) -> FormulaWordsFacts {
        let record = sample.flatMap { editor.shape(inFile: $0) }
        let types = editor.registry.contributions(to: QueryAskFacts.self).first { $0.value.tag == FormulaWordsPlugin.typesTag }?.value.text(for: editor, question: words)
        let values = values(besides: slot, on: record)
        var rows: [FormulaWordsFacts.Row] = [], around: [FormulaWordsFacts.Row] = [], inRows: Set<ShapeID> = []
        for (list, held) in zip(lists, held) {
            if let row = list.row {
                rows.append(told(list.label, row, held: held))
                inRows.formUnion(held?.shapes ?? [])
            } else if let held, !held.shapes.isEmpty, !held.shapes.allSatisfy(inRows.contains) {
                // What a row says already isn't said again as what the arrows lead to.
                around.append(told(list.label, nil, held: held))
            }
        }
        return FormulaWordsFacts(
            words: words, fills: fills(slot, on: record), shape: shape(record), today: index.today().iso,
            values: Array(values.prefix(FormulaWordsLimits.values)), valuesLeftOut: max(0, values.count - FormulaWordsLimits.values),
            rows: Array(rows.prefix(FormulaWordsLimits.rows)), rowsLeftOut: max(0, rows.count - FormulaWordsLimits.rows), around: around, types: types ?? "")
    }

    /// What the formula fills, and what it takes.
    private func fills(_ slot: String, on record: AnyShapeRecord?) -> String {
        if slot.isEmpty { return "a value with no name yet: the words say what it is" }
        // One of a property's many slots is called as its target captions it: its key says nothing.
        if let target = record.flatMap({ index.target(slot, of: $0.kind) }), type(of: target).hasManySlots {
            let caption = target.caption(of: slot)
            return type(of: target).holdsSeveral ? "\(caption). \(FormulaWordsFacts.takesSeveral)" : caption
        }
        if slot.hasPrefix("$") { return "\(slot): a property every shape has, which a formula reads as \(slot.dropFirst())" }
        let value = names.values.first { $0.key == slot }
        return "\(value?.label ?? FormulaText.words(ofKey: slot)) (\(value?.kind.told ?? "of any kind"))"
    }

    /// The shape, or what a formula is for: its title and kind, and its types.
    private func shape(_ record: AnyShapeRecord?) -> String {
        let titles = key.givers.compactMap { index.names(for: FormulaNamesKey([$0]))?.title?.onOneLine }
        let type = titles.isEmpty ? "of no type" : (titles.count == 1 ? "of the type " : "of the types ") + titles.joined(separator: " and ")
        guard let record else { return "a shape \(type)" }
        let kind = editor.registry.label(of: record.kind).name.lowercased()
        return title(of: record.id).map { "\($0), a \(kind) \(type)" } ?? "an untitled \(kind) \(type)"
    }

    /// Every value the shape answers to besides the one being filled, its types' and its own, each with what it comes to on the sample.
    private func values(besides slot: String, on record: AnyShapeRecord?) -> [FormulaWordsFacts.Value] {
        let given = names.values.filter { $0.key != slot }.map { value in
            FormulaWordsFacts.Value(name: FormulaText.saying(value.label), kind: value.kind.told, comes: record.flatMap { comes(value.key, on: $0) })
        }
        guard let record else { return given }
        return given + ownKeys(of: record, besides: names).filter { $0 != slot }.map { key in
            FormulaWordsFacts.Value(name: FormulaText.saying(FormulaText.words(ofKey: key)), kind: nil, comes: comes(key, on: record))
        }
    }

    /// What a value comes to on a shape, as a formula would write it; nil where its formula has no answer (it is still worked out, or
    /// has a problem).
    private func comes(_ key: String, on record: AnyShapeRecord) -> String? {
        if let value = index.value(in: key, on: record) { return value.written }
        return index.sources(of: record.id)[key] == nil ? FormulaValue.blank.written : nil
    }

    /// What a shape has of its own that no type names: typed on it, or by a formula of its own.
    private func ownKeys(of record: AnyShapeRecord, besides names: FormulaNames?) -> [String] {
        let given = Set(names?.values.map(\.key) ?? []), typed = index.typedKeys(of: record)
        let worked = index.answers(of: record.id).keys.sorted().filter { !typed.contains($0) && !$0.hasPrefix("$") }
        return (typed + worked).filter { !given.contains($0) && !$0.isEmpty }
    }

    /// A list: what its shapes are and what they and the arrows that led to them hold, as its relationship says and as they are on the
    /// sample, and how many it has there, with their titles where they are few.
    private func told(_ label: String, _ row: FormulaNames.Row?, held: Held?) -> FormulaWordsFacts.Row {
        let opened = label == FormulaNames.inside ? seenInside(held?.shapes ?? []) : []
        var read = Said(), arrows = Said()
        for key in row?.far ?? [] { read.add(index.names(for: key)) }
        for shape in Self.spread((held?.shapes ?? []) + opened) { add(shape, to: &read) }
        for arrow in Self.spread(held?.arrows ?? []) { add(arrow, to: &arrows) }
        var here: String?
        if let shapes = held?.shapes {
            here = shapes.isEmpty ? "none" : shapes.count == 1 ? "1 shape" : "\(shapes.count) shapes"
            if (1...FormulaWordsLimits.titled).contains(shapes.count) { here? += ": " + shapes.map { title(of: $0) ?? "an untitled one" }.joined(separator: ", ") }
            if !opened.isEmpty { here? += ", and \(opened.count) in the frames among them" }
        }
        func most(_ said: Said) -> [FormulaWordsFacts.Value] { Array(said.values.prefix(FormulaWordsLimits.farValues)) }
        return FormulaWordsFacts.Row(name: FormulaText.saying(label), types: read.types, values: most(read),
                                     valuesLeftOut: max(0, read.values.count - FormulaWordsLimits.farValues), arrowValues: most(arrows),
                                     rows: Array(read.rows.prefix(FormulaWordsLimits.rows)), allTheWay: row.flatMap(allTheWay), here: here)
    }

    /// The query that takes a row all the way, where what it leads to are more shapes of a type the shape is of, so each has the row in
    /// turn (the steps before a step): along arrows alone, of whatever kinds of shape, and nothing else that joins them. Nil for any
    /// other row, for one read from both ends, and for a type whose title is too long to tell whole.
    private func allTheWay(_ row: FormulaNames.Row) -> String? {
        let ends = Set(row.searches.map(\.nearIsStart))
        guard ends.count == 1, let isStart = ends.first, let topology = editor.topology,
              let type = key.givers.first(where: { row.far.contains(FormulaNamesKey([$0])) }),
              let title = index.names(for: FormulaNamesKey([type]))?.title, !title.isEmpty, title == title.onOneLine,
              var edge = row.declared.lazy.compactMap({ topology.edges(carriedBy: $0).first(where: \.isConnection)?.type }).first else { return nil }
        while let parent = topology.types.parent(of: edge) { edge = parent }
        return "{:is-a(\(title.written(in: "\""))):\(isStart ? "downstream-of" : "upstream-of")(:scope, \(edge.rawValue))}"
    }

    /// As many of these as are looked at, in their order and from all over them: what is first in the file may all be of one type, and
    /// what comes round in turn at one step may too, so no two steps are the same.
    private static func spread(_ shapes: [ShapeID]) -> [ShapeID] {
        guard shapes.count > FormulaWordsLimits.looked else { return shapes }
        let turn = (5.0.squareRoot() - 1) / 2
        return (0..<FormulaWordsLimits.looked).map { Int((Double($0) * turn).truncatingRemainder(dividingBy: 1) * Double(shapes.count)) }.sorted().map { shapes[$0] }
    }

    /// What is in the places among these whose shapes are seen around them (a sprint's columns), which a formula that reads a value of
    /// what is inside looks into.
    private func seenInside(_ shapes: [ShapeID]) -> [ShapeID] {
        guard let topology = editor.topology else { return [] }
        var found: [ShapeID] = [], next = shapes.prefix(FormulaWordsLimits.looked)[...]
        while let shape = next.popFirst(), found.count < FormulaWordsLimits.looked {
            guard let kind = editor.shape(inFile: shape)?.kind, editor.registry.containingKinds.contains(kind) else { continue }
            let inside = topology.children(of: shape).filter { child in editor.shape(inFile: child).map { index.key(of: $0) != nil } ?? false }
            found += inside
            next += inside
        }
        return found
    }

    /// The types some shapes are of, the values they have and their rows, each once, in the order they are come by.
    private struct Said {
        var types: [String] = []
        var rows: [String] = []
        var values: [FormulaWordsFacts.Value] = []
        private var seen: Set<String> = []
        private var keys: Set<FormulaNamesKey> = []

        mutating func add(_ names: FormulaNames?) {
            guard let names else { return }
            if let title = names.title?.onOneLine, !types.contains(title) { types.append(title) }
            for value in names.values { add(value.label, value.kind.told) }
            for row in names.rows {
                let name = FormulaText.saying(row.label, afterDot: true)
                if !rows.contains(name) { rows.append(name) }
            }
        }

        mutating func add(_ label: String, _ kind: String?) {
            guard seen.insert(label.lowercased()).inserted else { return }
            values.append(FormulaWordsFacts.Value(name: FormulaText.saying(label, afterDot: true), kind: kind, comes: nil))
        }

        /// Whether shapes of these names haven't been met.
        mutating func isNew(_ key: FormulaNamesKey) -> Bool { keys.insert(key).inserted }
    }

    /// Adds what a shape is, and what it has of its own.
    private func add(_ shape: ShapeID, to said: inout Said) {
        guard let record = editor.shape(inFile: shape), let key = index.key(of: record) else { return }
        let names = index.names(for: key)
        if said.isNew(key) { said.add(names) }
        for own in ownKeys(of: record, besides: names) {
            said.add(FormulaText.words(ofKey: own), index.value(in: own, on: record)?.kindWords)
        }
    }

    /// What a shape is called, as a query in braces says it; nil for one with no title.
    private func title(of shape: ShapeID) -> String? {
        guard let title = editor.queries?.title(of: shape), !title.isEmpty else { return nil }
        return title.written(in: "\"")
    }
}

extension FormulaValue {
    /// As a formula writes it: a number whole or to six places, text in single quotes, `yes`, `no`, a day `2026-12-31`, `blank`, a list
    /// in brackets.
    var written: String {
        switch self {
        case .blank: "blank"
        case .number(let number): number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : number.formatted(.number.grouping(.never).precision(.fractionLength(0...6)).locale(Locale(identifier: "en_US_POSIX")))
        case .text(let text): text.written(in: "'")
        case .yes(let yes): yes ? "yes" : "no"
        case .day(let day): day.iso
        case .shape: "a shape"
        case .list(let items): "[" + items.prefix(FormulaWordsLimits.farValues).map(\.written).joined(separator: ", ") + (items.count > FormulaWordsLimits.farValues ? ", …]" : "]")
        case .group(let members): "{" + members.sorted { $0.key < $1.key }.prefix(FormulaWordsLimits.farValues).map { "\($0.key.onOneLine): \($0.value.written)" }.joined(separator: ", ") + "}"
        }
    }

    /// What a value nothing defines is, as a kind is said (`FormulaKind.words`); nil where that says nothing.
    var kindWords: String? {
        let kind: FormulaKind = switch self {
        case .number: .number
        case .text: .text
        case .yes: .yesNo
        case .day: .day
        case .blank, .shape, .list, .group: .any
        }
        return kind.told
    }
}

extension FormulaKind {
    /// What it is called (`words`), on one line whatever its choices say.
    fileprivate var told: String? { words?.split(whereSeparator: \.isNewline).joined(separator: " ") }
}

extension String {
    /// On one line, and cut where it is long: a title or a value somebody wrote never reads as more of the request than itself.
    fileprivate var onOneLine: String {
        let line = split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > FormulaWordsLimits.text ? line.prefix(FormulaWordsLimits.text) + "…" : line
    }

    /// The same in quotes, one in it written so that it doesn't end it.
    fileprivate func written(in quote: Character) -> String {
        "\(quote)" + onOneLine.reduce(into: "") { result, character in
            if character == quote || character == "\\" { result.append("\\") }
            result.append(character)
        } + "\(quote)"
    }
}
