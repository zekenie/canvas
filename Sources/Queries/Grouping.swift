import Canvas
import CanvasRPC
import Foundation
import QueryLanguage

// A query's matches put together: how many there are of each author, what their additions come to, the longest wait by repository. What they are
// grouped by and what is added up are attributes, named as a test names one (`author`, `fieldValues.status`, `pulls.checks`) and read as a
// test reads it, whatever plugin says it; or what every shape has, its kind and what it is inside. Worked out off the main actor, over the
// snapshot the query itself was answered over.

/// How to put a query's matches together (`QueryRequest.grouping`).
public struct QueryGrouping: Sendable, Equatable {
    /// What is made of an attribute's values, by its name in a formula.
    public enum Function: String, Sendable, CaseIterable {
        case sum, avg, min, max
    }

    /// One attribute's values, made into one.
    public struct Measure: Sendable, Equatable {
        public var function: Function
        /// The attribute, as a test names it.
        public var of: String

        public init(_ function: Function, of attribute: String) {
            self.function = function
            of = attribute
        }
    }

    /// What every shape can be grouped by, beside its attributes: an attribute some kind has of the same name is that attribute.
    public enum Place: String, Sendable, CaseIterable {
        /// Its kind.
        case kind
        /// The nearest shape it is inside, a frame or a subboard.
        case inside
    }

    /// Attributes, or a `Place`'s word, each as written. None: everything is one.
    public var by: [String]
    public var measures: [Measure]

    public init(by: [String] = [], _ measures: [Measure] = []) {
        self.by = by
        self.measures = measures
    }
}

/// A query's matches put together.
public struct QueryGroups: Sendable, Equatable {
    /// What a group's shapes have in common, of one of the things they were grouped by.
    public enum Value: Sendable, Hashable {
        /// They have none.
        case none
        case text(String)
        case number(Double)
        case flag(Bool)
        /// A UTC day, `2026-12-08`, as a test of a date compares one.
        case day(String)
        /// A shape, by its id and what it is called.
        case shape(ShapeID, String)
    }

    /// What a measure came to.
    public struct Measured: Sendable, Equatable {
        /// Nil where no shape has a value to go by.
        public var value: JSONValue?
        /// How many of the shapes have none: what the value leaves out.
        public var without: Int
    }

    public struct Group: Sendable, Equatable {
        /// One for each thing grouped by, in order.
        public var values: [Value]
        public var count: Int
        /// One for each measure, in order.
        public var measured: [Measured]
    }

    public var grouping: QueryGrouping
    /// Every match together.
    public var whole: [Measured]
    /// The first of them, at most the request's limit: by day or number in its order, by anything else the largest first; those with no value last.
    public var groups: [Group]
    /// How many there are, listed or not.
    public var count: Int
}

// MARK: Reading what is asked

/// A grouping, read against the vocabulary: which attribute of each kind each name is.
struct GroupPlan: Sendable {
    enum Key: Sendable {
        case place(QueryGrouping.Place)
        case attribute(GroupedAttribute)
    }

    let grouping: QueryGrouping
    let keys: [Key]
    /// Each measure's attribute.
    let measured: [GroupedAttribute]

    /// The tests its attributes are read as: what they go by (a format, what shapes show) is what a query that tests them goes by.
    var tests: [QueryPlan] {
        keys.compactMap { if case .attribute(let attribute) = $0 { attribute.test } else { nil } } + measured.map(\.test)
    }
}

/// An attribute a group reads values of.
struct GroupedAttribute: Sendable {
    let name: String
    /// How it's read of each kind that has it: a name, or a property, at the end of a path where one is written.
    let sources: [ShapeKind: AttributeReader.Source]
    let paths: [ShapeKind: PathTest]
    /// `[name]`, resolved.
    let test: QueryPlan
}

extension QueryState {
    /// Refuses a grouping that can't be asked, whatever query it goes with.
    public func check(_ grouping: QueryGrouping) throws(QueryError) { _ = try read(grouping) }

    /// A grouping's attributes, found as a test of each is: refused as that is, with the one like it, and for one that holds things with
    /// members and no word of which.
    func read(_ grouping: QueryGrouping) throws(QueryError) -> GroupPlan {
        var keys: [GroupPlan.Key] = [], measured: [GroupedAttribute] = []
        for name in grouping.by {
            if let place = QueryGrouping.Place(rawValue: name), !vocabulary.isAttribute(name) {
                keys.append(.place(place))
            } else {
                keys.append(.attribute(try attribute(name, orElse: QueryGrouping.Place.allCases.map(\.rawValue))))
            }
        }
        for measure in grouping.measures {
            let attribute = try attribute(measure.of)
            guard attribute.sources.contains(where: { kind, source in attribute.paths[kind] != nil || Self.measures(source, by: measure.function) }) else {
                let what = measure.function == .min || measure.function == .max ? "numbers or dates" : "numbers"
                throw QueryError(.invalidValue, "\(measure.of) isn't \(what), so it has no \(measure.function.rawValue).", hint: "Group by it, or count what has it: [\(measure.of)].")
            }
            measured.append(attribute)
        }
        return GroupPlan(grouping: grouping, keys: keys, measured: measured)
    }

    private func attribute(_ written: String, orElse words: [String] = []) throws(QueryError) -> GroupedAttribute {
        let text = "[\(written)]"
        guard let read = try? SelectorList(parsing: text).selectors, read.count == 1, read[0].compounds.count == 1, read[0].compounds[0].head == nil,
              read[0].compounds[0].part == nil, read[0].compounds[0].filters.count == 1, case .attribute(let named) = read[0].compounds[0].filters[0], named.op == nil else {
            throw QueryError(.syntax, "\"\(written)\" isn't the name of an attribute.", hint: "Name one, or a value inside one: fieldValues.status.")
        }
        let test: QueryPlan
        do throws(QueryError) { test = try check(text) } catch {
            // Where in the query it goes wrong is nowhere: it isn't in the query.
            var refusal = error
            refusal.span = nil
            refusal.errors = []
            if refusal.hint == nil, !words.isEmpty { refusal.hint = "`query-vocabulary` lists each kind's attributes; \(words.joined(separator: " and ")) are every shape's." }
            throw refusal
        }
        var sources: [ShapeKind: AttributeReader.Source] = [:], paths: [ShapeKind: PathTest] = [:], insides: Set<String> = []
        for entry in vocabulary.kinds {
            guard let attribute = entry.attribute(named.name) else { continue }
            if attribute.isName {
                if named.path.isEmpty { sources[entry.kind] = .names }
                continue
            }
            guard named.path.isEmpty || attribute.shape.holdsMembers else { continue }
            // What reads as one of its members (a type as written) is grouped as it reads.
            let reads = entry.schema.readsAs(attribute.name, at: named.path)
            let members = named.path + (reads.map { [$0] } ?? [])
            if members.isEmpty, attribute.shape.holdsMembers, attribute.shape != .json {
                insides.formUnion(entry.schema.unknownMember(of: attribute.name, at: [""])?.known ?? [])
                continue
            }
            sources[entry.kind] = .property(attribute.shape)
            if !members.isEmpty {
                paths[entry.kind] = PathTest(members: members, op: nil, literal: "", ignoringCase: false,
                                             namedBy: reads == nil ? nil : entry.schema.namedBy(attribute.name, at: named.path))
            }
        }
        guard !sources.isEmpty else {
            let which = insides.isEmpty ? "Say which: \(written).status, by its name." : "Say which: \(insides.sorted().map { "\(written).\($0)" }.joined(separator: ", "))."
            throw QueryError(.invalidValue, "\(written) holds values of its own.", hint: which)
        }
        return GroupedAttribute(name: named.name, sources: sources, paths: paths, test: test)
    }

    /// Whether a property's values can be what a function takes.
    private static func measures(_ source: AttributeReader.Source, by function: QueryGrouping.Function) -> Bool {
        guard case .property(var shape) = source else { return false }
        while case .array(let items) = shape { shape = items }
        switch shape {
        case .number, .json, .object: return true
        case .string(let format, _, _): return format == KindSchema.dateTime && (function == .min || function == .max)
        default: return false
        }
    }
}

// MARK: Putting together

/// Values met one after another, for whatever is made of them.
private struct Tally {
    private var sum = 0.0, numbers = 0, least = Double.infinity, most = -Double.infinity
    private var earliest: (at: Date, written: JSONValue)?, latest: (at: Date, written: JSONValue)?
    var without = 0

    mutating func add(_ values: [JSONValue], for function: QueryGrouping.Function) {
        var had = false
        for value in values {
            if let number = value.numberValue {
                guard number.isFinite else { continue }
                (sum, numbers, least, most) = (sum + number, numbers + 1, Swift.min(least, number), Swift.max(most, number))
                had = true
            } else if function == .min || function == .max, let at = TypedTest.instant(value) {
                if earliest.map({ at < $0.at }) ?? true { earliest = (at, value) }
                if latest.map({ at > $0.at }) ?? true { latest = (at, value) }
                had = true
            }
        }
        if !had { without += 1 }
    }

    func made(by function: QueryGrouping.Function) -> QueryGroups.Measured {
        let value: JSONValue? = switch function {
        case .sum: numbers == 0 ? nil : .number(sum)
        case .avg: numbers == 0 ? nil : .number(sum / Double(numbers))
        case .min: numbers == 0 ? earliest?.written : .number(least)
        case .max: numbers == 0 ? latest?.written : .number(most)
        }
        return QueryGroups.Measured(value: value, without: without)
    }
}

extension Evaluation {
    /// The matches put together, `limit` groups of them. A shape with several values of what it's grouped by (who was asked to review it) is in
    /// the group of each, once.
    func groups(of ids: [ShapeID], by plan: GroupPlan, limit: Int) throws(EvaluationStop) -> QueryGroups {
        let functions = plan.grouping.measures.map(\.function)
        var measured: [[[JSONValue]]] = []
        for attribute in plan.measured { measured.append(try values(of: attribute, in: ids)) }
        var keyed: [[[QueryGroups.Value]]] = []
        for key in plan.keys {
            switch key {
            case .place(.kind): keyed.append(ids.map { id in entry(id).map { [.text($0.record.kind.rawValue)] } ?? [] })
            case .place(.inside): keyed.append(try holders(of: ids))
            case .attribute(let attribute): keyed.append(try values(of: attribute, in: ids).map { $0.compactMap(Self.group) })
            }
        }
        let none = [Tally](repeating: Tally(), count: functions.count)
        var whole = none, tallies: [[QueryGroups.Value]: (count: Int, tallies: [Tally])] = [:]
        for index in ids.indices {
            try checkEvery(index)
            for (measure, function) in functions.enumerated() { whole[measure].add(measured[measure][index], for: function) }
            guard !keyed.isEmpty else { continue }
            var places: [[QueryGroups.Value]] = [[]]
            for values in keyed {
                let each = values[index].isEmpty ? [.none] : values[index]
                places = places.flatMap { place in each.map { place + [$0] } }
            }
            for place in Set(places) {
                var group = tallies[place] ?? (0, none)
                group.count += 1
                for (measure, function) in functions.enumerated() { group.tallies[measure].add(measured[measure][index], for: function) }
                tallies[place] = group
            }
        }
        // By day or number they are in its order; by anything else the largest is first.
        let isOrdered = !tallies.isEmpty && tallies.keys.allSatisfy { $0[0].isOrdered }
        let ordered = tallies.sorted { a, b in
            if (a.key[0] == .none) != (b.key[0] == .none) { return b.key[0] == .none }
            if isOrdered, a.key[0] != b.key[0] { return a.key[0] < b.key[0] }
            if a.value.count != b.value.count { return a.value.count > b.value.count }
            return a.key.lexicographicallyPrecedes(b.key)
        }
        func made(_ tallies: [Tally]) -> [QueryGroups.Measured] { zip(tallies, functions).map { $0.made(by: $1) } }
        return QueryGroups(grouping: plan.grouping, whole: made(whole),
                           groups: ordered.prefix(limit).map { QueryGroups.Group(values: $0.key, count: $0.value.count, measured: made($0.value.tallies)) },
                           count: tallies.count)
    }

    /// Each shape's values of an attribute, each once where it's met: a list's items, what a path comes to; none for a shape that has none.
    private func values(of attribute: GroupedAttribute, in ids: [ShapeID]) throws(EvaluationStop) -> [[JSONValue]] {
        try readNames(ids.filter { id in entry(id).map { attribute.sources[$0.record.kind] == .names } ?? false })
        if showsMembers(of: attribute.name), !attribute.paths.isEmpty {
            try readShown(of: ids.filter { id in entry(id).map { attribute.sources[$0.record.kind] != nil } ?? false })
        }
        var held: [JSONValue?] = [], naming: [ShapeID] = []
        for (index, id) in ids.enumerated() {
            try checkEvery(index)
            guard let entry = entry(id), let source = attribute.sources[entry.record.kind] else {
                held.append(nil)
                continue
            }
            switch source {
            case .names: held.append(name(id).map(JSONValue.string))
            case .property(let shape):
                let value = shownValue(attribute.name, of: entry, shape: shape, isPath: attribute.paths[entry.record.kind] != nil)
                held.append(value)
                naming += attribute.paths[entry.record.kind]?.namedShapes(in: value) ?? []
            }
        }
        if !naming.isEmpty { try readNames(naming) }
        return zip(ids, held).map { id, value in
            guard let value, let kind = entry(id)?.record.kind else { return [] }
            guard let path = attribute.paths[kind] else { return value.each }
            return path.reached(in: value, names: { self.name($0) }).map(\.value)
        }
    }

    /// The nearest shape each is inside, by its id and what it's called.
    private func holders(of ids: [ShapeID]) throws(EvaluationStop) -> [[QueryGroups.Value]] {
        let holders = ids.map { ancestors($0).first }
        try readNames(Array(Set(holders.compactMap { $0 })))
        return holders.map { holder in holder.map { [.shape($0, containerName($0))] } ?? [] }
    }

    /// What a value groups a shape under: text with something in it, a number, yes or no, the day of a moment.
    private static func group(_ value: JSONValue) -> QueryGroups.Value? {
        switch value {
        case .string(let text):
            if case .instant(let at)? = QueryDates.value(of: text) { return .day(at.formatted(.iso8601.year().month().day())) }
            if case .day? = QueryDates.value(of: text) { return .day(text) }
            return text.isEmpty ? nil : .text(text)
        case .number(let number): return number.isFinite ? .number(number) : nil
        case .bool(let flag): return .flag(flag)
        case .null, .array, .object: return nil
        }
    }

    private func checkEvery(_ index: Int) throws(EvaluationStop) {
        if index % QueryBudget.cancellationStride == 0 { try checkCancelled() }
    }
}

extension JSONValue {
    /// Its items, however deep, for a list; else itself; nothing for null.
    fileprivate var each: [JSONValue] {
        switch self {
        case .array(let items): items.flatMap(\.each)
        case .null: []
        default: [self]
        }
    }
}

extension QueryGroups.Value: Comparable {
    fileprivate var isOrdered: Bool {
        switch self {
        case .none, .number, .day: true
        default: false
        }
    }

    private var rank: Int {
        switch self {
        case .number: 0
        case .day: 1
        case .flag: 2
        case .text: 3
        case .shape: 4
        case .none: 5
        }
    }

    /// Numbers by size, days by date, text as a person sorts it, and those with none last.
    public static func < (a: Self, b: Self) -> Bool {
        switch (a, b) {
        case (.number(let a), .number(let b)): a < b
        case (.day(let a), .day(let b)): a < b
        case (.flag(let a), .flag(let b)): a && !b
        case (.text(let a), .text(let b)): order(a, b) ?? (a < b)
        case (.shape(let a, let one), .shape(let b, let other)): order(one, other) ?? (a.description < b.description)
        default: a.rank < b.rank
        }
    }

    private static func order(_ a: String, _ b: String) -> Bool? {
        let order = a.localizedStandardCompare(b)
        return order == .orderedSame ? nil : order == .orderedAscending
    }
}
