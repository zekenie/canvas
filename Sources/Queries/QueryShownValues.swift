import Canvas
import CanvasRPC

// Values a shape shows that it doesn't hold: a plugin works them out and keeps them, off the document, under members of an
// attribute (`[fieldValues.averageOrder>50]`). A path into that attribute's members finds one wherever none is typed, so a test reads
// what the shape shows; a row says them in a member of its own, apart from what was typed; and everything else (the bare
// attribute, `:contains`, `properties`) reads what is typed.

/// What a plugin keeps of the values shapes show, type-erased: what `prepare` took on the main actor is handed back as it was to
/// `members`. Only the sugar makes one (`registrar.queryShownValues`).
public struct QueryShownValues: Sendable {
    let attribute: String
    let member: String
    let prepare: @MainActor (CanvasEditor) -> any Sendable
    let members: @Sendable (AnyShapeRecord, any Sendable, (ShapeID) -> String?) -> JSONObject
    let isArriving: @MainActor (CanvasEditor) -> Bool
    /// The properties whose value a shape shows where it holds none, by attribute, each with the name its moves are told under; asked
    /// once of the registry.
    let properties: @MainActor (Registry) -> [String: String]
    /// A shape's value of one of them: nil where it shows none.
    let property: @Sendable (AnyShapeRecord, any Sendable, String) -> JSONValue?
}

/// What says which values shapes show beyond those they hold: at most one plugin.
public enum QueryShown {}

extension QueryShown: KeyedExtensionPoint {
    public typealias Contribution = QueryShownValues
    public static var owner: PluginID { .queries }
    public static func uniqueKeys(of _: QueryShownValues, for _: ShapeTarget) -> [AnyHashable] { [QueryPointKey(name: "query shown values")] }
    public static func summary(of shown: QueryShownValues, for _: ShapeTarget) -> String {
        "query shown values of \(shown.attribute) member \(shown.member)"
    }

    /// The attribute is a word a query can write bare, and the member one a row doesn't have already.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for shown in registry.contributions(to: QueryShown.self) {
            func refuse(_ reason: String) -> RegistryError { .invalid(point: "QueryShown", reason: "\(shown.pluginID) \(reason)") }
            guard isIdentifier(shown.value.attribute) else {
                throw refuse("says what shapes show under the attribute \"\(shown.value.attribute)\", which a query can't write: a letter or _, then letters, digits, - and _")
            }
            let member = shown.value.member
            guard isIdentifier(member) else { throw refuse("gives rows the member \"\(member)\", which isn't a word a row can carry") }
            guard !QueryRow.ownKeys.contains(member) else { throw refuse("gives rows the member \(member), which a row has of its own") }
            if let word = registry.contributions(to: QueryWords.self).first(where: { $0.value.memberNames.contains(member) }) {
                throw refuse("gives rows the member \(member), which :\(word.value.word) (\(word.pluginID)) gives them")
            }
        }
    }
}

extension PluginRegistrar {
    /// The values shapes show beyond those they hold, under members of `attribute`: a query's `[attribute.a]` reads one where the shape
    /// holds none, and a row has them in `member`, apart from its properties. `prepare` runs on the main actor in the turn the query takes
    /// up the file, for a query that tests a path into the attribute or lists rows: take a value kept as they change, O(1). `members`
    /// says a shape's anywhere, asking for the names of the shapes it says (it is asked again with a name that had to be read).
    /// `isArriving`: some are still being worked out, so a query that goes by them waits (`QueryRequest.settle`). The plugin says when
    /// one moves (`QueryState.shownValuesMoved`). At most one plugin.
    ///
    /// `properties` names the shapes' properties whose value a shape shows where it holds none (`[color="red"]` finds a task a formula
    /// turned red): by attribute, the name its moves are told under (`color`, `$color`); `property` says one shape's value of one of them, from
    /// what `prepare` took, nil for none. A test of such an attribute reads what is shown where nothing is held, and the bare
    /// attribute with it.
    public mutating func queryShownValues<Prepared: Sendable>(of attribute: String, member: String,
                                                              prepare: @escaping @MainActor (CanvasEditor) -> Prepared,
                                                              members: @escaping @Sendable (AnyShapeRecord, Prepared, _ name: (ShapeID) -> String?) -> JSONObject,
                                                              properties: @escaping @MainActor (Registry) -> [String: String] = { _ in [:] },
                                                              property: @escaping @Sendable (AnyShapeRecord, Prepared, _ attribute: String) -> JSONValue? = { _, _, _ in nil },
                                                              isArriving: @escaping @MainActor (CanvasEditor) -> Bool) {
        contribute(QueryShownValues(attribute: attribute, member: member, prepare: { prepare($0) },
                                    members: { record, prepared, name in (prepared as? Prepared).map { members(record, $0, name) } ?? [:] },
                                    isArriving: isArriving, properties: properties,
                                    property: { record, prepared, attribute in (prepared as? Prepared).flatMap { property(record, $0, attribute) } }),
                   to: QueryShown.self)
    }
}

extension QueryWordDeclaration {
    /// The members the word adds to the rows it matches.
    fileprivate var memberNames: [String] {
        if case .pseudoClass(let behavior) = meaning { behavior.memberNames } else { [] }
    }
}

extension QueryPlan {
    /// The members it tests of an attribute, the first of each path.
    func members(testedOf attribute: String) -> Set<String> {
        Set(uses.paths.lazy.filter { $0.attribute == attribute }.compactMap(\.members.first))
    }

    /// What moves of the values shapes show are told under that it goes by: the members it tests of `attribute`, and the name of each
    /// property it tests that shapes show a value of (`properties`, by attribute).
    func shownNames(of attribute: String, properties: [String: String]) -> Set<String> {
        members(testedOf: attribute).union(uses.attributes.compactMap { properties[$0] })
    }
}

extension QueryReader {
    /// The values shapes may show and not hold (`registrar.queryShownValues`) that a plan tests, by member. This reader reads only
    /// those that are held, so a test of one that no shape holds finds nothing.
    public func shownMembers(testedBy plan: QueryPlan) -> Set<String> {
        vocabulary.shown.map { plan.shownNames(of: $0.attribute, properties: vocabulary.shownProperties) } ?? []
    }
}

extension QueryState {
    /// Values shapes show have moved with no commit (`registrar.queryShownValues`), by the members they are under: each standing
    /// query that tests one of those asks the shapes again, and those who keep answers of their own are told.
    public func shownValuesMoved(_ moved: [ShapeID: Set<String>]) {
        guard !moved.isEmpty, let shown = vocabulary.shown else { return }
        for query in standing.all { query.heardShown(moved, of: shown.attribute, properties: vocabulary.shownProperties) }
        let members = moved.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        for hear in shownListeners { hear { text in !(self.tested(by: text)?.shown.isDisjoint(with: members) ?? true) } }
    }

    /// What a text goes by of the values that move with no commit; nil for one that can't be read, which is read again when it is next
    /// asked of.
    func tested(by text: String) -> TestedValues? {
        if let known = shownTested[text] { return known }
        guard let plan = try? check(text, binding: .scope) else { return nil }
        if shownTested.count >= 1_000 { shownTested = [:] }
        let tested = TestedValues(shown: vocabulary.shown.map { plan.shownNames(of: $0.attribute, properties: vocabulary.shownProperties) } ?? [],
                                  attributes: plan.uses.attributes, searchesText: plan.uses.searchesText)
        shownTested[text] = tested
        return tested
    }

    /// Calls `body` as values shapes show move with no commit, the live ones too (`liveValuesMoved`), with whether a query's text tests any of them: for a plugin that keeps
    /// answers it asks for itself (`matches`), which a commit would have had it ask again.
    public func onShownValuesMoved(_ body: @escaping @MainActor (_ reads: (String) -> Bool) -> Void) { shownListeners.append(body) }
}
