import Canvas
import Formulas
import Foundation
import Queries
import Topology
import Types

// The shapes of a file by what they are called, and the numbers and days they hold, for the titles a quote in braces goes on to and the
// values said by a shape's title. Read off the main actor, from the file as it was taken up; to look one up is a search in order, whatever
// the file holds.

struct FileTitles: Sendable {
    /// A number or a day some shape holds, where no other shape is called as that one is.
    struct Value: Sendable {
        let shape: ShapeID
        let title: String
        let label: String
    }

    /// Things in the order of the letters and digits of a key, and of one key as they were put there.
    private struct Shelf<Item: Sendable>: Sendable {
        private let keys: [String]
        private let items: [Item]

        init(_ all: [(key: String, item: Item)]) {
            let sorted = all.enumerated().sorted { ($0.element.key, $0.offset) < ($1.element.key, $1.offset) }.map(\.element)
            keys = sorted.map(\.key)
            items = sorted.map(\.item)
        }

        /// Hands over what is kept under the keys that begin so, until it is told to stop.
        func forEach(from prefix: String, _ body: (Item) -> Bool) {
            var low = 0, high = keys.count
            while low < high {
                let middle = (low + high) / 2
                if keys[middle] < prefix { low = middle + 1 } else { high = middle }
            }
            while low < keys.count, keys[low].hasPrefix(prefix), body(items[low]) { low += 1 }
        }
    }

    /// The values by the letters of `title label`, and by those of the label alone.
    private struct Values: Sendable {
        let byTitle: Shelf<Value>
        let byLabel: Shelf<Value>

        init(_ all: [Value]) {
            byTitle = Shelf(all.map { (SuggestionReading.plain($0.title + $0.label), $0) })
            byLabel = Shelf(all.map { (SuggestionReading.plain($0.label), $0) })
        }
    }

    /// The titles, and the values of shapes of no type and of some, each on the board in view and then on the others.
    private let titles: [Shelf<String>]
    private let plain: [Values]
    private let typed: [Values]
    private let byShape: [ShapeID: [Value]]
    /// All of them in that order, and as they are matched loosely (`near`, NearWords.swift).
    let allTitles: [String]
    let allValues: [Value]
    let titleLabels: Labels
    let valueLabels: Labels
    /// Those of them that have a type.
    private let ofTypes: Set<ShapeID>
    /// The one shape called so; nil in it where several are.
    private let shapes: [String: ShapeID?]

    /// The one shape called so; nil for none, and for several, which no title tells apart.
    func shape(called title: String) -> ShapeID? { shapes[title] ?? nil }

    func isOfType(_ shape: ShapeID) -> Bool { ofTypes.contains(shape) }

    /// The titles that go on from a word, each once, those of the board in view first.
    func titles(from word: String, limit: Int) -> [String] {
        var found: [String] = []
        for shelf in titles {
            shelf.forEach(from: SuggestionReading.plain(word)) { title in
                if found.count < limit, !found.contains(title) { found.append(title) }
                return found.count < limit
            }
        }
        return found
    }

    /// The values said by a title that go on from a word, `Flights cost` or `cost` alone: those of `first`, then the board in view's, then the
    /// rest. `plainOnly`: those of shapes of no type alone.
    func values(from word: String, limit: Int, first: [ShapeID], besides: Set<ShapeID>, plainOnly: Bool) -> [Value] {
        let word = SuggestionReading.plain(word)
        var found: [Value] = []
        func take(_ value: Value) -> Bool {
            if found.count < limit, !besides.contains(value.shape), !found.contains(where: { $0.shape == value.shape && $0.label == value.label }) { found.append(value) }
            return found.count < limit
        }
        func goesOn(_ value: Value) -> Bool {
            [value.title + value.label, value.label].contains { SuggestionReading.plain($0).hasPrefix(word) }
        }
        for shape in first where found.count < limit && !(plainOnly && ofTypes.contains(shape)) { for value in byShape[shape] ?? [] where goesOn(value) { _ = take(value) } }
        for board in titles.indices {
            for values in plainOnly ? [plain[board]] : [plain[board], typed[board]] where found.count < limit {
                values.byTitle.forEach(from: word, take)
                values.byLabel.forEach(from: word, take)
            }
        }
        return found
    }

    // MARK: Reading them

    private struct Met {
        let record: AnyShapeRecord
        let isShown: Bool
        let key: FormulaNamesKey
    }

    /// Reads the file as it is now. Nil once the editor has gone.
    @MainActor
    static func read(_ editor: CanvasEditor, _ index: FormulaIndex) async -> FileTitles? {
        guard let reader = try? editor.queries?.reader() else { return nil }
        let values = index.values, shown = editor.board
        let kinds = Set(editor.registry.kinds.filter { editor.registry.properties(for: $0).contains(FieldValuesProperty.key) })
        let names: @MainActor @Sendable ([FormulaNamesKey]) -> [FormulaNamesKey: FormulaNames] = { [weak index] keys in
            Dictionary(uniqueKeysWithValues: keys.compactMap { key in index?.names(for: key).map { (key, $0) } })
        }
        let reading = Task.detached(priority: .userInitiated) { () async -> FileTitles? in
            var met: [Met] = []
            reader.topology.forEachShape { record, board in
                if kinds.contains(record.kind), !record.isOpaque { met.append(Met(record: record, isShown: board == shown, key: values.key(of: record) ?? FormulaNamesKey([]))) }
            }
            var titles: [String?]?
            while titles == nil {
                do throws(QueryReaderStop) {
                    titles = try reader.names(of: met.map(\.record.id))
                } catch {
                    guard case .needsMain = error else { return nil }
                    do { try await reader.answer() } catch { return nil }
                }
            }
            return FileTitles(met, titles ?? [], values, await names(Array(Set(met.map(\.key)))))
        }
        return await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
    }

    private init(_ met: [Met], _ names: [String?], _ held: FormulaValues, _ keys: [FormulaNamesKey: FormulaNames]) {
        var shapes: [String: ShapeID?] = [:]
        for (met, title) in zip(met, names) { if let title { shapes[title] = shapes.keys.contains(title) ? .some(nil) : met.record.id } }
        var titles: [[(key: String, item: String)]] = [[], []], plain: [[Value]] = [[], []], typed: [[Value]] = [[], []], byShape: [ShapeID: [Value]] = [:], ofTypes: Set<ShapeID> = []
        for (met, title) in zip(met, names) {
            guard let title else { continue }
            let board = met.isShown ? 0 : 1, isType = met.record[TypeSchemaProperty.self] != nil
            titles[board].append((SuggestionReading.plain(title), title))
            guard !isType, case met.record.id?? = shapes[title] else { continue }
            let values = held.held(by: met.record).compactMap { key, value -> Value? in
                switch value {
                case .number, .day: Value(shape: met.record.id, title: title, label: keys[met.key]?.values.first { $0.key == key }?.label ?? FormulaText.words(ofKey: key))
                default: nil
                }
            }
            guard !values.isEmpty else { continue }
            byShape[met.record.id] = values
            if met.key.givers.isEmpty {
                plain[board] += values
            } else {
                typed[board] += values
                ofTypes.insert(met.record.id)
            }
        }
        self.shapes = shapes
        self.titles = titles.map(Shelf.init)
        self.plain = plain.map(Values.init)
        self.typed = typed.map(Values.init)
        self.byShape = byShape
        self.ofTypes = ofTypes
        allTitles = titles.flatMap { $0.map(\.item) }
        allValues = titles.indices.flatMap { plain[$0] + typed[$0] }
        titleLabels = Labels(allTitles)
        valueLabels = Labels(allValues.map { "\($0.title) \($0.label)" })
    }
}
