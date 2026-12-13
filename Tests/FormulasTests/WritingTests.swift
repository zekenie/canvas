@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import Foundation
import TestKit

// A formula as it is kept means what it meant as it was typed, on every shape it is for, whatever its names are called then and
// whatever any of them is called after: over files whose names are the language's own words, other scripts', full of quotes, or
// one name of several things.

private let odd = [
    "total", "Total", "to tal", "TOTAL", "total 2", "Total cost", "2026 budget", "not paid",
    "it's", "say \"hi\"", "a\\b", "a.b", "x{y}", "[x]", "Größe", "grosse", "価格", "цена", "Цена",
    "مجموع", "💰", "e\u{301}te\u{301}", "\u{e9}t\u{e9}", "İstanbul", "ﬁne", "- x", "a-b", "a b c", "aBC", "orders", "Order", "$color", "_x", "x_y", "1", "½",
] + "today me title Color inside parent from arrow sum count and if yes blank or".split(separator: " ").map(String.init)

@MainActor
private struct Writer {
    let h: EditorHarness
    var random: SplitMix64
    /// The rows and titles the formula being written has said, by what each is called.
    private var said: [String: Set<ShapeID>] = [:]
    /// The types' values by what they are kept under, which no two of a type's share.
    static let types = [id(1), id(2)]
    static let relationships = [id(3), id(4)]
    static let notes = (10 ..< 18).map { id($0) }

    init(seed: UInt64) throws {
        var random = SplitMix64(state: seed)
        func pick(_ items: [String]) -> String { items[Int(random.next() % UInt64(items.count))] }
        var shapes: [AnyShapeRecord] = [], keys: [ShapeID: [String]] = [:]
        for type in Self.types {
            var fields = [field("mark")]
            while fields.count < 5 {
                let key = pick(odd)
                if key != "$color", !fields.contains(where: { $0.key == key }) { fields.append(field(key, .number, random.next() % 3 == 0 ? key : pick(odd))) }
            }
            keys[type] = fields.map(\.key)
            shapes.append(FormulasTests.type(type, pick(odd), fields))
        }
        for type in Self.relationships { shapes.append(FormulasTests.type(type, pick(odd), [], relates: true)) }
        // Each relationship from the first type to the second, so each gives either type a row.
        for (n, relationship) in Self.relationships.enumerated() {
            shapes.append(record(id(5 + n * 2), Link(from: id(1), to: relationship), pick(odd)))
            shapes.append(record(id(6 + n * 2), Link(from: relationship, to: id(2)), pick(odd)))
        }
        for (n, note) in Self.notes.enumerated() {
            let type = Self.types[n % 2]
            let values = Dictionary(uniqueKeysWithValues: keys[type]!.enumerated().map { ($1, JSONValue.number(Double(1 + $0 + n * 10))) })
            shapes.append(record(note, Chore(unit), pick(odd), of: [type], values))
        }
        for n in 0 ..< 8 {
            shapes.append(record(id(30 + n), Link(from: Self.notes[(n % 4) * 2], to: Self.notes[(n * 3 % 4) * 2 + 1]), of: [Self.relationships[n % 2]]))
        }
        h = try EditorHarness(plugins: goods(), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
        self.random = random
    }

    private mutating func number(_ bound: Int) -> Int { Int(random.next() % UInt64(bound)) }
    mutating func pick<T>(_ items: [T]) -> T { items[number(items.count)] }

    func key(_ type: ShapeID) -> FormulaNamesKey { FormulaNamesKey([type]) }
    func names(_ type: ShapeID) -> FormulaNames { Goods.names(of: key(type), in: h.editor) }

    /// A name after a dot: bare where it is a word, and in either quotes.
    private mutating func quoted(_ name: String) -> String {
        let isWord = name.range(of: "^[a-z][a-z0-9]*$", options: .regularExpression) != nil
        if isWord, number(2) == 0 { return name }
        let quote = pick(["'", "\""])
        return quote + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: quote, with: "\\" + quote) + quote
    }

    /// A value of a type as a person writes it: what its row says, what it is kept under, or either in capitals.
    private mutating func value(of type: ShapeID) -> String {
        let value = pick(names(type).values)
        // "Größe" in capitals is another word.
        let capitals = value.label.uppercased()
        return quoted(pick([value.label, value.label, value.key, capitals.lowercased() == value.label.lowercased() ? capitals : value.label]))
    }

    private func isWord(_ name: String) -> Bool {
        name.range(of: "^[a-zA-Z][a-zA-Z0-9]*$", options: .regularExpression) != nil && !["and", "or", "not", "if", "yes", "no", "blank", "me", "today"].contains(name.lowercased())
    }

    private mutating func row(of type: ShapeID) -> String {
        let row = pick(names(type).rows)
        said[row.label, default: []].insert(row.declared[0])
        return quoted(row.label)
    }

    /// A note by its title, which nothing else is called: a title of several is kept as it is written, and so is one a row is called.
    mutating func title() -> String {
        let captions = Goods.records(in: h.editor).map { $0[Caption.self] }
        guard let title = pick(Self.notes.map { h.editor.shape(inFile: $0)?[Caption.self] }.filter { title in captions.count { $0 == title } == 1 } + [nil]) else { return "{chore}" }
        said[title, default: []].insert(id(0))
        return "{\"" + title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"}"
    }

    /// A formula that calls no two rows by one name, nor a row as a title: a name is kept with one shape.
    mutating func formula(for type: ShapeID) -> String {
        while true {
            said = [:]
            let formula = part(for: type) + " + " + part(for: type)
            if said.values.allSatisfy({ $0.count == 1 }) { return formula }
        }
    }

    private mutating func part(for type: ShapeID) -> String {
        let far = type == id(1) ? id(2) : id(1)
        return switch number(8) {
        case 7:
            // A test's bare names are the item's: only one that is a word can be said.
            if let word = names(far).values.filter({ isWord($0.label) && isWord($0.key) }).randomElement(using: &random) { "sum(me.\(row(of: type))[\(word.label) > 30].mark)" } else { "1" }
        case 0: "me.\(value(of: type))"
        case 1:
            if let word = names(type).values.filter({ isWord($0.label) }).randomElement(using: &random) { word.label } else { "2" }
        case 2, 3: "sum(me.\(row(of: type)).\(value(of: far)))"
        case 4: "sum(me.\(row(of: type)).\(row(of: far)).\(value(of: type)))"
        case 5: "sum(me.\(row(of: type))[mark > me.\(value(of: type))].\(value(of: far)))"
        default: "sum(\(title()).mark)"
        }
    }

    /// Calls something in the file something else.
    mutating func rename() -> String {
        let name = pick(odd)
        switch number(3) {
        case 0:
            let type = pick(Self.types), key = pick(names(type).values.map(\.key).filter { $0 != "mark" })
            h.relabel(type, key, name)
            return "\(key) \u{2192} \(name)"
        case 1:
            let shape = pick(Self.notes)
            let before = h.editor.shape(inFile: shape)?[Caption.self] ?? ""
            h.rename(shape, name)
            return "{\(before)} \u{2192} \(name)"
        default:
            h.rename(pick(Self.relationships + [id(5), id(6), id(7), id(8)]), name)
            return "a row \u{2192} \(name)"
        }
    }

    func shapes(of type: ShapeID) -> [ShapeID] { Self.notes.filter { h.editor.shape(inFile: $0)?[Sorts.self] == [type] } }

    /// What a formula comes to on each shape of a type.
    func comes(_ formula: FormulaText, for type: ShapeID) -> [String] {
        let plain = PlainAnswers(h.editor)
        return shapes(of: type).map { plain.comes(formula, for: key(type), on: $0) }
    }
}

@MainActor let writingTests = Suite("What a formula is kept as", [
    test("is what was typed, on every shape it is for, whatever anything is called then and after") {
        let seeds = ProcessInfo.processInfo.environment["FORMULA_FILES"].flatMap { UInt64($0) } ?? 8
        var tried = 0, wrong: [String] = []
        for seed in 1 ... seeds {
            var writer = try Writer(seed: seed)
            let formulas = writer.h.formulas
            var kept: [(typed: String, type: ShapeID, kept: FormulaText, comes: [String])] = []
            for _ in 0 ..< 6 {
                let type = writer.pick(Writer.types), typed = FormulaText(writer.formula(for: type), order: .labelsFirst)
                let comes = writer.comes(typed, for: type)
                let bound = formulas.bound(typed, for: writer.key(type)), then = writer.comes(bound, for: type)
                if then != comes, comes.allSatisfy({ Double($0) != nil }) { wrong.append("\(seed): \(typed.text) is kept as \(bound.text) \(bound.names), which comes to \(then), not \(comes)") }
                if comes.allSatisfy({ Double($0) != nil }) { kept.append((typed.text, type, bound, comes)); tried += 1 }
            }
            var renamed: [String] = []
            for _ in 0 ..< 6 {
                renamed.append(writer.rename())
                for one in kept {
                    let now = writer.comes(one.kept, for: one.type), key = writer.key(one.type)
                    let worded = formulas.worded(one.kept, for: key), reads = writer.comes(worded, for: one.type)
                    let again = formulas.bound(worded, for: key), then = writer.comes(again, for: one.type)
                    if now != one.comes { wrong.append("\(seed): \(one.typed), kept as \(one.kept.text) \(one.kept.names), comes to \(now), not \(one.comes), after \(renamed)") }
                    if reads != now { wrong.append("\(seed): \(one.kept.text) is worded as \(worded.text) \(worded.names), which comes to \(reads), not \(now), after \(renamed)") }
                    if then != now { wrong.append("\(seed): \(worded.text) is kept as \(again.text) \(again.names), which comes to \(then), not \(now), after \(renamed)") }
                }
            }
        }
        expect(tried > Int(seeds) * 3, "\(tried)")
        expect(wrong.isEmpty, "\(wrong.count)\n" + wrong.prefix(12).joined(separator: "\n"))
    },
    test("a value called as a word of the language is kept by its key, and said in quotes after a dot") {
        let h = try shop()
        let customers = FormulaNamesKey([id(1)])
        @MainActor func kept(_ text: String) -> String { h.formulas.bound(FormulaText(text, order: .labelsFirst), for: customers).text }
        @MainActor func shown(_ text: String) -> String { h.formulas.worded(FormulaText(text), for: customers).text }
        for word in ["me", "today"] {
            h.relabel(id(1), "averageOrder", word)
            expectEqual(kept("me.'\(word)' > 50"), "me.averageOrder > 50")
            expectEqual(kept("\(word) = blank"), "\(word) = blank", "bare it is the language's")
            expectEqual(shown("averageOrder > 50"), "me.'\(word)' > 50")
        }
    },
    test("a row and a value that are called the same are each kept as what they are") {
        let h = try shop()
        let orders = FormulaNamesKey([id(2)])
        @MainActor func kept(_ text: String) -> FormulaText { h.formulas.bound(FormulaText(text, order: .labelsFirst), for: orders) }
        h.rename(id(4), "mean")
        h.relabel(id(1), "averageOrder", "mean")
        let mean = kept("mean.mean")
        expectEqual(mean, FormulaText("mean.averageOrder", names: ["mean": id(4)]))

        h.rename(id(4), "by")
        expectEqual(h.formulas.worded(mean, for: orders), FormulaText("by.mean", names: ["by": id(4)], order: .labelsFirst))

        // As one is worded, a row may be called what a value beside it is kept under: that says its key in capitals.
        let customers = FormulaNamesKey([id(1)]), both = FormulaText("count(orders) + unpaid", names: ["orders": id(5)])
        h.relabel(id(1), "unpaid", "owing")
        h.rename(id(5), "unpaid")
        let worded = h.formulas.worded(both, for: customers)
        expectEqual(worded, FormulaText("count(unpaid) + owing", names: ["unpaid": id(5)], order: .labelsFirst))
        let again = h.formulas.bound(worded, for: customers)
        expectEqual(again, FormulaText("count(unpaid) + UNPAID", names: ["unpaid": id(5)]))
        expectEqual(h.formulas.worded(again, for: customers), worded)
    },
    test("which row a name is says what the names after it are, where others have values called so") {
        let h = try shop(), customers = FormulaNamesKey([id(1)])
        h.relabel(id(1), "averageOrder", "mean order")
        h.editor.transact { $0.insert(type(id(70), "Crate", [field("weight", .number, "mean order"), field("whose", .text, "placed by")])) }
        expectEqual(h.formulas.bound(FormulaText("sum(orders.placed by.mean order)", order: .labelsFirst), for: customers),
                    FormulaText("sum(orders.placed by.averageOrder)", names: ["orders": id(5), "placed by": id(4)]))
        let either = FormulaText("sum({chore}.mean order)", order: .labelsFirst)
        expectEqual(h.formulas.bound(either, for: customers).text, either.text, "either may be meant")
    },
    test("a row keeps the arrow it was kept with, of several that declare one called so") {
        let h = try shop(), orders = FormulaNamesKey([id(2)])
        h.link(id(6), from: id(2), to: id(3))
        h.rename(id(6), "placed by")
        @MainActor func kept(_ text: String, _ key: FormulaNamesKey, with arrow: ShapeID) -> ShapeID? {
            h.formulas.bound(FormulaText(text, names: ["placed by": arrow]), for: key).names["placed by"]
        }
        for arrow in [id(4), id(6)] {
            expectEqual(kept("placed by.region", orders, with: arrow), arrow)
            expectEqual(kept("count({chore}.placed by)", FormulaNamesKey([id(1)]), with: arrow), arrow, "off shapes nothing is known of")
        }
    },
    test("a title whose shape has gone is kept with it, for when it is back") {
        let h = try shop(), formula = FormulaText("{\"Acme\"}.region & {\"Bolt\"}.region", names: ["Acme": id(10), "Bolt": id(11)])
        h.rename(id(11), "Nut")
        h.editor.transact { $0.delete(inFile: [id(10)]) }
        let worded = h.formulas.worded(formula, for: FormulaNamesKey([id(1)]))
        expectEqual(worded.names["Acme"], id(10))
        expectEqual(worded.names["Nut"], id(11))
    },
])
