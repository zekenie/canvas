import Canvas
import CanvasRPC
import Foundation
import QueryLanguage
import Topology

// A query asked of one shape by itself, on a board or on none: a plugin that knows of things that have no shape here yet (a pull request on
// the person's plate) makes the record one would have and asks whether it is one that is meant. So only what a shape says of itself can be asked:
// its kind, its attributes and its words, whatever plugin says them (`LiveValues`), and not, either and both of those.

/// A query that asks only what a shape says of itself (`QueryState.question(_:)`).
public struct ShapeQuestion: Sendable {
    let plan: QueryPlan
    /// What it asks, as the language writes it.
    public var canonical: String { plan.canonical }
}

extension QueryState {
    /// `text` as a question of one shape by itself: refused as any query is, and for a word that goes by where a shape is, what it connects to,
    /// which one it is or what only the editor or another plugin can say.
    public func question(_ text: String) throws(QueryError) -> ShapeQuestion {
        let plan = try checkStored(text)
        var asksMore = false
        for item in plan.root.items {
            item.forEachNode { node in
                switch node.op {
                case .all, .kinds, .attribute, .contains, .not, .is, .and: break
                default: asksMore = true
                }
            }
        }
        guard !asksMore else {
            throw QueryError(.unsupported, "Only what a shape says of itself can be asked here: its kind, its attributes and its words.",
                             hint: "Leave out where it is and what it connects to: [status=done].")
        }
        return ShapeQuestion(plan: plan)
    }

    /// Whether `record` is one a question means; nil where that goes by a value nobody has said yet (`LiveReading.why`). One known in part is
    /// gone by as far as it's known, as a query goes by it.
    public func judge(_ question: ShapeQuestion, of record: AnyShapeRecord) -> Bool? {
        guard let editor, let topology = editor.topology, let kind = vocabulary.kind(record.kind) else { return nil }
        var values = record.propertiesJSON ?? [:]
        for attribute in kind.attributes { if let reading = attribute.reading { values[attribute.name] = values[attribute.name].flatMap(reading.read) } }
        let said = live(of: record)
        for (name, value) in said?.values ?? [:] where value != .null && kind.attribute(name)?.live != nil { values[name] = value }
        var formats: [String: (String) -> String] = [:]
        if !question.plan.uses.textFormats.isEmpty {
            let file = QueryFilePreparation(snapshot: topology.snapshot(.resolved), registry: registry, editor: editor, read: nil)
            let preparation = QueryPreparation(editor: editor, file: file)
            for type in question.plan.uses.textFormats {
                guard let format = vocabulary.textFormats[type] else { continue }
                let prepared = format.prepare(preparation)
                formats[type] = { format.read($0, record.id, prepared) }
            }
        }
        func read(_ attribute: QueryVocabulary.AttributeEntry) -> JSONValue? {
            guard let value = values[attribute.name], let format = attribute.mediaType.flatMap({ formats[$0] }) else { return values[attribute.name] }
            if case .array(let items) = value { return .array(items.map { item in item.stringValue.map { .string(format($0)) } ?? item }) }
            return value.stringValue.map { .string(format($0)) } ?? value
        }
        func called(_ record: AnyShapeRecord) -> String? {
            vocabulary.kind(record.kind)?.names == .derived ? vocabulary.naming?.derived(record, registry) : vocabulary.naming?.named(record)
        }
        let name = called(record)

        /// Any that holds is enough; else one that isn't known leaves the whole not known.
        func any(_ answers: some Sequence<Bool?>) -> Bool? {
            var isKnown = true
            for answer in answers {
                if answer == true { return true }
                if answer == nil { isKnown = false }
            }
            return isKnown ? false : nil
        }
        func holds(_ node: PlanNode) -> Bool? {
            switch node.op {
            case .all: return true
            case .kinds(let kinds): return kinds.contains(record.kind)
            case .attribute(let attribute, let readers):
                guard let reader = readers.first(where: { $0.kinds.contains(record.kind) }), let entry = kind.attribute(attribute) else { return false }
                guard case .property(let shape) = reader.source else { return reader.test.holds(name: name) }
                let value = read(entry)
                if value == nil, said?.why(attribute) != nil { return nil }
                return reader.test.holds(value, shape: shape, names: { editor.file.record($0).flatMap(called) })
            case .contains(let text):
                func isThere(_ string: String) -> Bool { string.range(of: text, options: .caseInsensitive) != nil }
                if name.map(isThere) == true || kind.attributes.contains(where: { !$0.isName && read($0)?.containsString(where: isThere) == true }) { return true }
                return said?.missing == nil ? false : nil
            case .not(let list): return any(list.items.lazy.map(holds)).map { !$0 }
            case .is(let list): return any(list.items.lazy.map(holds))
            case .and(let nodes): return any(nodes.lazy.map { holds($0).map { !$0 } }).map { !$0 }
            default: return false
            }
        }
        return any(question.plan.root.items.lazy.map(holds))
    }
}
