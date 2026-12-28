import Canvas
import CanvasRPC
import Foundation
import Queries

// Values a kind's shapes have that no board keeps (Queries' `registrar.liveValues`: what GitHub says of a pull request), as formulas read
// them. Each is a value of the shape's own, called what its plugin calls it: `sum(inside.additions)`, `count({pull-request}[state = 'open'])`.
// Every shape of the kind has all of them, so one that is known to be nothing is blank and no slip; and they are names the file has
// whether or not it has a shape of the kind yet, so a count kept for cards still to come reads. What is typed on the shape, or worked
// out for it, under the same key comes first.
//
// One nobody has said yet is not blank: a total that passed it over would be short and not say so. What reads it waits for that shape,
// and so does what goes by a query that passed one over (`QueryTerms.unanswered`).

/// The live values kinds have, as the registry has them.
struct FormulaLiveValues: Sendable {
    private let byKind: [ShapeKind: [LiveValue]]
    /// What the values called so are, by letters and digits alone, whatever kinds have them.
    let kinds: [String: [FormulaKind]]

    @MainActor
    init(registry: Registry) {
        byKind = LiveValues.declared(in: registry)
        var kinds: [String: [FormulaKind]] = [:]
        for kind in registry.kinds {
            for value in byKind[kind] ?? [] {
                let plain = FormulaWords.plain(value.name), what = FormulaKind(value.kind)
                if kinds[plain]?.contains(what) != true { kinds[plain, default: []].append(what) }
            }
        }
        self.kinds = kinds
    }

    /// What a kind's shapes have, in the order its plugin gives them.
    func values(of kind: ShapeKind) -> [LiveValue] { byKind[kind] ?? [] }

    func value(_ name: String, of kind: ShapeKind) -> LiveValue? { byKind[kind]?.first { $0.name == name } }
}

/// What a shape says of one of its live values.
enum LiveAnswer {
    case value(FormulaValue)
    /// Nobody has said yet, and why.
    case missing(String)
}

extension FormulaLiveValues {
    /// What `reading` says of a value of `record`; nil for a name that is none of its kind's. One that isn't known and that the kind keeps
    /// too is what the record has, as a query reads it.
    func answer(_ name: String, of record: AnyShapeRecord, _ reading: LiveReading?) -> LiveAnswer? {
        guard let value = value(name, of: record.kind) else { return nil }
        if let why = reading?.why(name) {
            if value.isKept, reading?.values[name] == nil, let kept = record.propertiesJSON?[name].map({ FormulaValue($0, as: value.kind) }), !kept.isBlank { return .value(kept) }
            return .missing(why)
        }
        return .value(reading?.values[name].map { FormulaValue($0, as: value.kind) } ?? .blank)
    }
}

extension FormulaKind {
    init(_ kind: LiveKind) {
        self = switch kind {
        case .text: .text
        case .number: .number
        case .yesNo: .yesNo
        case .date: .day
        case .choice(let words): .choice(words.map(FormulaValue.text))
        case .list, .records: .any
        }
    }
}

extension FormulaValue {
    /// A live value as a formula reads it: a moment is the day it was here, and words are words whatever they look like.
    init(_ json: JSONValue, as kind: LiveKind) {
        switch (kind, json) {
        case (.date, .string(let text)):
            self = (try? Date(text, strategy: .iso8601)).map { .day(FormulaDay($0, in: .current)) } ?? FormulaDay(typed: text).map(FormulaValue.day) ?? .blank
        case (.text, .string(let text)), (.choice, .string(let text)): self = text.isEmpty ? .blank : .text(text)
        case (.list(let items), .array(let all)): self = .list(all.map { FormulaValue($0, as: items) })
        case (.records(let members), .array(let all)):
            self = .list(all.map { record in
                .group(Dictionary(members.compactMap { member in record.objectValue?[member.name].map { (member.name, FormulaValue($0, as: member.kind)) } },
                                  uniquingKeysWith: { first, _ in first }))
            })
        default: self = FormulaValue(json)
        }
    }
}

extension Trouble {
    /// A shape whose live value nobody has said.
    init(unanswered shape: ShapeID, _ why: String) {
        self.init(shape: shape, problem: FormulaProblem(.waits, short: "isn’t known yet", message: why + ".", shapes: [shape]))
    }
}

extension FormulaIndex {
    /// Live values of these shapes have moved, with no commit: what reads them is worked out again.
    func liveValuesMoved(_ moved: Dictionary<ShapeID, Set<String>>.Keys) {
        letGoAtOnce()
        guard let file else { return }
        inbox.written.formUnion(moved.filter { file.record($0) != nil })
        goOnceSettled()
    }

    /// The values a shape has that no board keeps, by what a formula calls them, each with what it is (`registrar.liveValues`).
    public func liveNames(of record: AnyShapeRecord) -> [(key: String, kind: FormulaKind)] {
        rules.live.values(of: record.kind).map { (key: $0.name, kind: FormulaKind($0.kind)) }
    }
}
