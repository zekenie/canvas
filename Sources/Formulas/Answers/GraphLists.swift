import Canvas
import Queries
import QueryLanguage
import Topology

// The lists formulas go through: a row a relationship gives, what is inside a place, what arrows lead to, what a query in braces
// finds. Each is kept with the shapes it went by to find what it did, so a change asks again only the lists that went by what it
// changed, and one that finds the same shapes in the same order leaves every formula through it as it was. What a query goes by
// that is no one shape (who is called something, what a plugin's word reads, the types of edges there are) is kept with the query.

/// A query in a formula, checked once.
struct KnownQuery {
    struct Key: Hashable {
        let text: String
        /// The shapes the titles it names mean (`FormulaText.names`).
        let names: [String: ShapeID]
        /// Whether it is asked about a shape, which `:scope` then is.
        let hasScope: Bool
    }

    let key: Key
    /// Nil until it is asked, and again once a shape it names has come or gone (a title is read as the shape it means while that is
    /// there, and as written while it isn't) or the file no longer has a type of edge it names.
    var plan: Result<QueryPlan, FormulaProblem>?
    /// What the last plan that was made goes by.
    var reads = QueryPlanReads()
    /// What the facts its words read said when its lists were last asked; nil for one that reads none.
    var facts: QueryFactMarks?
    var lists = RefSet<KnownList>()
}

/// Who is called something queries look shapes up by: what a title means is every shape's name, which no shape an answer met says.
struct KnownTitle {
    var shapes: Set<ShapeID>
    var queries = RefSet<KnownQuery>()
}

/// A row a relationship gives, with the queries that find its arrows.
struct KnownRow {
    struct Search {
        let query: QueryRef
        /// Which end of each arrow the row's shape is at; what the row holds is at the other.
        let nearIsStart: Bool
    }

    let row: FormulaNames.Row
    let searches: [Search]
}

/// The shapes one shape leads to one way, or that a query in braces finds.
struct KnownList {
    enum Kind: Hashable {
        case row(RowRef)
        case inside, parent, incoming, outgoing, from, to
        case query(QueryRef)
    }

    struct Key: Hashable {
        let kind: Kind
        /// Nil for a query that is the same for every shape.
        let shape: ShapeRef?
    }

    /// What of the shapes it went by, beside whether they are there, of what kind and where, may have changed what it found.
    struct Reads {
        /// What their records say.
        var records = false
        /// Their edges of these types; nil for every type.
        var types: Set<EdgeTypeID>? = []
        /// What is inside them.
        var places = false
        /// Where on their board they are.
        var boxes = false
        /// Whether the shapes their edges lead to are there.
        var ends = false
        /// What shapes their values name are called now (an endpoint's body, the type note's title): a wide answer says nothing of which.
        var namesInValues = false

        func reads(_ type: EdgeTypeID) -> Bool { types?.contains(type) ?? true }

        mutating func add(_ other: Reads) {
            records = records || other.records
            types = types.flatMap { mine in other.types.map { mine.union($0) } }
            places = places || other.places
            boxes = boxes || other.boxes
            ends = ends || other.ends
            namesInValues = namesInValues || other.namesInValues
        }
    }

    let key: Key
    let node: NodeRef
    var isAsked = false
    /// What it found, in file order; for a query, the shapes alone.
    var items: [FormulaItem] = []
    var found: [ShapeID] = []
    /// Why it can't be asked.
    var problem: FormulaProblem?
    /// A shape it passed over, nobody having said yet what it went by there: the first in file order.
    var unanswered: Trouble?

    var reads = Reads()
    /// The shapes it went by, and those of them it went by the edges of; none for one that went by every shape or too many to say
    /// (`isWide`).
    var met: [ShapeRef] = []
    var edged: [ShapeRef] = []
    var isWide = false
    /// What a wide query's answer stands on, to ask it of a few shapes alone.
    var terms: QueryTerms?
    /// The shapes it holds and the arrows that led to them, whose places in the file's order are its order.
    var held: [ShapeRef] = []

    /// In the list of those to ask again (`FormulaGraph.unasked`); and of which shapes alone, nil for whole.
    var isUnasked = false
    var partly: Set<ShapeID>?

    /// About how many shapes asking it went by.
    var size: Int { Swift.max(items.count, found.count, met.count, terms?.ids.count ?? 0) }
}

extension FormulaGraph {
    // MARK: Finding rows

    func list(_ kind: KnownList.Kind, _ shape: ShapeRef?) -> ListRef {
        let key = KnownList.Key(kind: kind, shape: shape)
        if let ref = listRefs[key] { return ref }
        let ref = lists.next
        lists.add(KnownList(key: key, node: addNode(.list(ref))))
        listRefs[key] = ref
        switch kind {
        case .query(let query): queries[query].lists.insert(ref)
        case .row(let row): for search in rows[row].searches { queries[search.query].lists.insert(ref) }
        default: break
        }
        return ref
    }

    /// One that says nothing of the shape it is for finds the same for every shape, and is the same query as one for none.
    func query(_ text: String, names: [String: ShapeID], hasScope: Bool) -> QueryRef {
        let key = KnownQuery.Key(text: text, names: self.names(names, in: text), hasScope: hasScope)
        let ref = queryRefs[key] ?? {
            let ref = queries.add(KnownQuery(key: key))
            queryRefs[key] = ref
            for shape in key.names.values { queriesNaming[shape, default: RefSet()].insert(ref) }
            return ref
        }()
        if hasScope, case .success(let plan) = plan(ref), !plan.usesScope { return query(text, names: names, hasScope: false) }
        return ref
    }

    /// Of the names a formula keeps, those a part of its text can say: formulas that say the same there share what it comes to,
    /// whatever else each names.
    func names(_ names: [String: ShapeID], in text: String) -> [String: ShapeID] {
        // A title with a quote in it is written another way than it is kept.
        names.isEmpty || text.contains("\\") ? names : names.filter { text.contains($0.key) }
    }

    func isAskable(_ query: QueryRef) -> Bool { if case .success = plan(query) { true } else { false } }

    func row(_ row: FormulaNames.Row) -> RowRef {
        if let ref = rowRefs[row] { return ref }
        let searches = row.searches.map { KnownRow.Search(query: query($0.query, names: [:], hasScope: true), nearIsStart: $0.nearIsStart) }
        let ref = rows.add(KnownRow(row: row, searches: searches))
        rowRefs[row] = ref
        return ref
    }

    /// A query as the engine checked it.
    func plan(_ query: QueryRef) -> Result<QueryPlan, FormulaProblem> {
        if let plan = queries[query].plan { return plan }
        let key = queries[query].key
        let plan = file.reader.plan(key.text, names: key.names, binding: key.hasScope ? .scope : nil).mapError { FormulaProblem(query: $0) }
        queries[query].plan = plan
        switch plan {
        case .success(let plan):
            refused.remove(query)
            queries[query].reads = plan.reads
            for shape in queries[query].reads.ids { queriesNaming[shape, default: RefSet()].insert(query) }
        case .failure:
            refused.insert(query)
        }
        return plan
    }

    /// A query is to be checked again once something asks it, and everything that did asks it again.
    private func checkAgain(_ query: QueryRef) {
        queries[query].plan = nil
        refused.remove(query)
        forgetBeside(query)
        askAgain(query)
    }

    private func askAgain(_ query: QueryRef) { queries[query].lists.forEach { again($0) } }

    /// Every query is to be checked again: the file is another one.
    func forgetPlans() { for index in 0 ..< queries.count { checkAgain(Ref(index)) } }

    /// Lets go of what a query goes by beside shapes.
    private func forgetBeside(_ query: QueryRef) {
        for title in queries[query].reads.titles {
            titles[title]?.queries.remove(query)
            guard let known = titles[title], known.queries.isEmpty else { continue }
            for shape in known.shapes { titled[shape] = nil }
            titles[title] = nil
        }
        queries[query].facts = nil
        factual.remove(query)
    }

    // MARK: What a change reaches

    /// Notes the lists a change may have changed, to be asked again. False where there is no time for it.
    func reach(_ change: FormulaChange) -> Bool {
        let topology = file.topology
        for id in change.placed { queriesNaming[id]?.forEach(checkAgain) }
        if !change.placed.isEmpty || !change.ends.isEmpty {
            let refused = refused
            refused.forEach(checkAgain)
        }
        // One that names a type of edge no plugin declares can be asked only while the file has one.
        let types = topology.presentTypes, gone = change.ends.keys.filter { !types.contains($0) }
        if !gone.isEmpty {
            for index in 0 ..< queries.count where gone.contains(where: { queries[Ref(index)].reads.edgeTypes?.contains($0) == true }) { checkAgain(Ref(index)) }
        }
        if change.hasMovedFacts {
            factual.forEach { query in
                guard case .success(let plan)? = queries[query].plan, let before = queries[query].facts else { return }
                if file.reader.factMarks(of: plan).moved(since: before) { askAgain(query) }
            }
        }

        for id in change.written {
            guard let shape = known(id) else { continue }
            let isPlaced = change.placed.contains(id)
            shapes[shape].met.forEach { if isPlaced || lists[$0].reads.records { again($0) } }
        }
        for id in change.moved {
            guard let shape = known(id) else { continue }
            shapes[shape].met.forEach { if lists[$0].reads.boxes { again($0) } }
        }
        for (type, ends) in change.ends {
            for id in ends {
                guard let shape = known(id) else { continue }
                shapes[shape].edged.forEach { if lists[$0].reads.reads(type) { again($0) } }
            }
        }

        // What a shape that came or was put elsewhere is inside now. A list that went by what it was inside went by the shape too, or
        // holds it.
        var looked: Set<ShapeID> = []
        func lookAround(from place: ShapeID?) {
            var place = place
            while let next = place, looked.insert(next).inserted {
                if let shape = known(next) { shapes[shape].met.forEach { if lists[$0].reads.places { again($0) } } }
                place = topology.parent(of: next)
            }
        }
        for id in change.placed {
            if let shape = known(id) { noteOrder(of: shape) }
            lookAround(from: topology.parent(of: id))
            // A place that moves in the file's order takes what is in it along.
            let held = topology.descendants(of: id)
            guard limit.allows(Cost.glance * held.count) else { return stop(.time) }
            for inside in held { if let shape = known(inside) { noteOrder(of: shape) } }
        }

        let byPlace = !change.placed.isEmpty
        wide.forEach { list in
            let reads = lists[list].reads
            if byPlace && (reads.places || reads.ends) || reads.namesInValues && !change.written.isEmpty || change.ends.keys.contains(where: reads.reads) {
                return again(list)
            }
            // Of every other shape it says what it said. What moved in the file's order with a place it is in is noted above.
            var asked = reads.records ? change.written : change.placed
            if reads.boxes { asked.formUnion(change.moved) }
            if !asked.isEmpty { again(list, of: asked) }
        }
        return true
    }

    /// Follows who is called what the queries look shapes up by: one is asked again once another shape is called so, or one no longer
    /// is. False where the run has to stop for a name.
    func followTitles(_ change: FormulaChange) -> Bool {
        guard !titles.isEmpty, !change.written.isEmpty else { return true }
        let ids = Array(change.written), names: [String?]
        do throws(QueryReaderStop) { names = try file.reader.names(of: ids) } catch { return stop(for: error) }
        for (id, name) in zip(ids, names) {
            let before = titled[id], now = name.flatMap { titles[$0] == nil ? nil : $0 }
            if before != now {
                titled[id] = now
                for title in [before, now].compactMap({ $0 }) {
                    if title == now { titles[title]?.shapes.insert(id) } else { titles[title]?.shapes.remove(id) }
                    titles[title]?.queries.forEach(askAgain)
                }
            } else if let now, change.placed.contains(id) {
                // Whether a title can stand for a place goes by what kinds of shapes are called so.
                titles[now]?.queries.forEach(askAgain)
            }
        }
        return true
    }

    /// Knows who is called what a query looks shapes up by, from now on.
    private func learnTitles(of query: QueryRef) throws(QueryReaderStop) {
        let wanted = queries[query].reads.titles, unknown = wanted.filter { titles[$0] == nil }
        if !unknown.isEmpty {
            let found = try file.reader.shapes(named: unknown)
            for title in unknown {
                titles[title] = KnownTitle(shapes: Set(found[title] ?? []))
                for shape in found[title] ?? [] { titled[shape] = title }
            }
        }
        for title in wanted { titles[title]?.queries.insert(query) }
    }

    /// The reader can't say something, yet or at all. False: the run stops for it.
    func stop(for error: QueryReaderStop) -> Bool {
        guard case .needsMain = error else { return stop(.stopped) }
        questions.isReaderWaiting = true
        return stop(.question)
    }

    /// A shape may be at another place in the file's order: the lists that hold it are in that order, and a loop names its shapes in it.
    private func noteOrder(of shape: ShapeRef) {
        shapes[shape].held.forEach { again($0, of: [shapes[shape].id]) }
        tellLoopsAgain(of: shape)
    }

    /// The loops a shape is in are told again, by the file's order as it is now.
    func tellLoopsAgain(of shape: ShapeRef) {
        for cell in shapes[shape].cells where nodes[cells[cell].node].outcome.isLoop { outdate(cells[cell].node) }
    }

    /// Notes that a list is to be asked again: whole, or, where a change can have touched only its answer for a few shapes, of those.
    func again(_ list: ListRef, of shapes: Set<ShapeID>? = nil) {
        guard lists[list].isAsked else { return }
        if lists[list].isUnasked {
            if let shapes, lists[list].partly != nil { lists[list].partly?.formUnion(shapes) } else { lists[list].partly = nil }
            return
        }
        lists[list].isUnasked = true
        lists[list].partly = shapes
        unasked.append(list)
    }

    // MARK: Asking

    /// Asks the lists that are to be asked again. False where it has to stop.
    func askLists() -> Bool {
        while let list = unasked.last {
            guard ask(list) else { return false }
            unasked.removeLast()
            lists[list].isUnasked = false
            lists[list].partly = nil
        }
        return true
    }

    /// Asks a list, for the first time or again. False where it has to wait, the run stopping for it.
    func ask(_ list: ListRef) -> Bool {
        guard limit.allows(cost(of: list)) else { return stop(.time) }
        #if DEBUG
        work.lists += 1
        #endif
        do throws(QueryReaderStop) {
            if try askPartly(list) { return true }
            #if DEBUG
            if lists[list].terms != nil { work.wholeLists += 1 }
            #endif
            put(try answer(lists[list].key), in: list)
            return true
        } catch {
            guard case .refused(let refusal) = error else { return stop(for: error) }
            put(ListAnswer(refused: FormulaProblem(query: refusal), asOf: lists[list].key.shape.map { shapes[$0].id }), in: list)
            return true
        }
    }

    /// About what asking a list takes.
    private func cost(of list: ListRef) -> Int {
        // One that was never asked may go by any of the file's shapes.
        var cost = Cost.list + Cost.met * (lists[list].isAsked ? lists[list].size : file.size)
        // Asked whole, one that looks shapes up by a title has every shape's name read.
        if lists[list].partly == nil, case .query(let query) = lists[list].key.kind, queries[query].plan == nil || !queries[query].reads.titles.isEmpty {
            cost += Cost.glance * file.size
        }
        return cost
    }

    /// Asks a wide query of the few shapes a change wrote, where nothing else it stands on has moved. False where it is to be asked
    /// whole.
    private func askPartly(_ list: ListRef) throws(QueryReaderStop) -> Bool {
        guard let partly = lists[list].partly, let terms = lists[list].terms, case .query(let query) = lists[list].key.kind,
              case .success(let plan) = plan(query) else { return false }
        let scope = lists[list].key.shape.map { shapes[$0].id }
        guard let matching = try file.reader.recheck(partly, of: plan, scope: scope, since: terms) else { return false }
        var found = lists[list].found
        // One that stays but was put elsewhere in the order is put back where it is now.
        let staying = found.filter { !partly.contains($0) }
        guard !(matching.isEmpty && staying.count == found.count) else { return true }
        found = merged(staying, inFileOrder(Array(matching)))
        var answer = ListAnswer(found: found, isWide: true, reads: lists[list].reads)
        answer.terms = terms
        answer.unanswered = lists[list].unanswered
        put(answer, in: list)
        return true
    }

    private struct ListAnswer {
        var items: [FormulaItem] = []
        var found: [ShapeID] = []
        var problem: FormulaProblem?
        var unanswered: Trouble?
        var met: [ShapeID] = []
        var edged: [ShapeID] = []
        var isWide = false
        var reads = KnownList.Reads()
        var terms: QueryTerms?

        init(found: [ShapeID] = [], isWide: Bool = false, reads: KnownList.Reads = KnownList.Reads()) {
            self.found = found
            self.isWide = isWide
            self.reads = reads
        }

        /// One that can't be asked: what may change that is kept with its query, but for whether the shape it is asked about is there.
        init(refused problem: FormulaProblem, asOf shape: ShapeID?) {
            self.problem = problem
            if let shape { met = [shape] }
        }
    }

    private func answer(_ key: KnownList.Key) throws(QueryReaderStop) -> ListAnswer {
        let topology = file.topology, asOf = key.shape.map { shapes[$0].id }
        var answer = ListAnswer()
        switch key.kind {
        case .query(let query):
            switch plan(query) {
            case .failure(let problem): return ListAnswer(refused: problem, asOf: asOf)
            case .success(let plan) where plan.usesScope && asOf == nil:
                // One that is asked about a shape, and of none: whether it can be is all there is to know.
                try learnTitles(of: query)
                try file.reader.check(plan)
            case .success(let plan):
                let terms = try terms(of: query, plan, asOf: asOf, in: &answer)
                answer.found = terms.ids
                answer.terms = terms.isWide ? terms : nil
            }
            return answer
        case .row, .inside, .parent, .incoming, .outgoing, .from, .to:
            guard let shape = key.shape else { return answer }
            let id = shapes[shape].id
            answer.met = [id]
            switch key.kind {
            case .row(let row):
                for search in rows[row].searches {
                    switch plan(search.query) {
                    case .failure(let problem): return ListAnswer(refused: problem, asOf: id)
                    case .success(let plan):
                        for arrow in try terms(of: search.query, plan, asOf: id, in: &answer).ids {
                            for edge in topology.edges(carriedBy: arrow) where edge.isConnection && (search.nearIsStart ? edge.source : edge.target) == id {
                                answer.items.append(FormulaItem(search.nearIsStart ? edge.target : edge.source, via: arrow))
                            }
                        }
                    }
                }
                // What is at the other end of each is read off the arrow's own edge, which is at this shape too.
                answer.edged.append(id)
                answer.reads.types = nil
                if rows[row].searches.count > 1 { answer.items = Array(Set(answer.items)) }
            case .inside:
                answer.items = topology.children(of: id).compactMap { child in
                    guard let record = topology.shape(child), !record.isOpaque, rules.hasBox(record.kind) else { return nil }
                    return FormulaItem(child)
                }
                answer.reads.places = true
                // In order as they are.
                return answer
            case .parent:
                answer.items = topology.parent(of: id).map { [FormulaItem($0)] } ?? []
            case .incoming, .outgoing:
                let isIncoming = key.kind == .incoming
                for edge in topology.edges(of: id, isIncoming ? .incoming : .outgoing) where edge.isConnection {
                    answer.items.append(FormulaItem(isIncoming ? edge.source : edge.target, via: edge.carrier))
                }
                answer.edged = [id]
                answer.reads.types = nil
            case .from, .to:
                for edge in topology.edges(carriedBy: id) where edge.isConnection {
                    answer.items.append(FormulaItem(key.kind == .from ? edge.source : edge.target))
                    // An edge that changes is told of by its ends, never by what carries it.
                    answer.edged += [edge.source, edge.target, edge.literalSource, edge.literalTarget]
                }
                answer.reads.records = true
                answer.reads.types = nil
            case .query: break
            }
            // An arrow may lead to a shape that is not there: once one comes it is in the list, with nothing said of the arrow.
            for item in answer.items where topology.shape(item.shape) == nil { answer.met.append(item.shape) }
            answer.items = inFileOrder(answer.items)
            return answer
        }
    }

    /// Asks a query, noting in `answer` what that went by.
    private func terms(of query: QueryRef, _ plan: QueryPlan, asOf shape: ShapeID?, in answer: inout ListAnswer) throws(QueryReaderStop) -> QueryTerms {
        try learnTitles(of: query)
        let terms = try file.reader.terms(of: plan, scope: shape), reads = queries[query].reads
        if !reads.facts.isEmpty {
            queries[query].facts = terms.facts
            factual.insert(query)
        }
        answer.met += terms.met
        answer.edged += terms.edged
        answer.isWide = answer.isWide || terms.isWide
        if answer.unanswered == nil, !terms.unanswered.isEmpty, let first = inFileOrder(Array(terms.unanswered.keys)).first {
            answer.unanswered = Trouble(unanswered: first, terms.unanswered[first] ?? "")
        }
        answer.reads.add(KnownList.Reads(reads))
        return terms
    }

    /// Keeps what a list came to, and says so where it is not what it was.
    private func put(_ answer: ListAnswer, in list: ListRef) {
        let before = lists[list]
        lists[list].isAsked = true
        lists[list].reads = answer.reads
        lists[list].terms = answer.terms
        if answer.isWide != before.isWide { if answer.isWide { wide.insert(list) } else { wide.remove(list) } }
        lists[list].isWide = answer.isWide
        if answer.reads.boxes != before.reads.boxes { if answer.reads.boxes { roaming.insert(list) } else { roaming.remove(list) } }

        lists[list].met = note(list, at: answer.isWide ? [] : answer.met, not: before.met, \.met)
        lists[list].edged = note(list, at: answer.isWide ? [] : answer.edged, not: before.edged, \.edged)
        let isOther = !before.isAsked || answer.items != before.items || answer.found != before.found || answer.problem != before.problem
            || answer.unanswered != before.unanswered
        guard isOther else { return nodes[before.node].checkedAt = revision }
        lists[list].held = note(list, at: answer.found + answer.items.map(\.shape) + answer.items.compactMap(\.via), not: before.held, \.held)
        lists[list].items = answer.items
        lists[list].found = answer.found
        lists[list].problem = answer.problem
        lists[list].unanswered = answer.unanswered
        nodes[before.node].mark = .settled
        nodes[before.node].checkedAt = revision
        changed(before.node)
    }

    /// A list nothing goes through any more.
    func forget(_ list: ListRef) {
        let key = lists[list].key
        for shape in lists[list].met { shapes[shape].met.remove(list) }
        for shape in lists[list].edged { shapes[shape].edged.remove(list) }
        for shape in lists[list].held { shapes[shape].held.remove(list) }
        wide.remove(list)
        roaming.remove(list)
        switch key.kind {
        case .query(let query): letGo(of: query, list)
        case .row(let row): for search in rows[row].searches { letGo(of: search.query, list) }
        default: break
        }
        listRefs[key] = nil
        lists[list] = KnownList(key: key, node: lists[list].node)
    }

    private func letGo(of query: QueryRef, _ list: ListRef) {
        queries[query].lists.remove(list)
        if queries[query].lists.isEmpty { forgetBeside(query) }
    }

    /// Notes a list at some shapes, and at those it was noted at before no more. The shapes' rows.
    private func note(_ list: ListRef, at ids: [ShapeID], not before: [ShapeRef], _ noted: WritableKeyPath<KnownShape, RefSet<KnownList>>) -> [ShapeRef] {
        let refs = refs(ids)
        for shape in before where shapes[shape].gatheredIn != lastGathering { shapes[shape][keyPath: noted].remove(list) }
        for shape in refs { shapes[shape][keyPath: noted].insert(list) }
        return refs
    }

    /// The rows of some shapes, each once: those gathered last (`KnownShape.gatheredIn`).
    private func refs(_ ids: [ShapeID]) -> [ShapeRef] {
        var refs: [ShapeRef] = []
        refs.reserveCapacity(ids.count)
        lastGathering += 1
        for id in ids {
            let ref = shape(id)
            guard shapes[ref].gatheredIn != lastGathering else { continue }
            shapes[ref].gatheredIn = lastGathering
            refs.append(ref)
        }
        return refs
    }

    // MARK: File order

    /// In file order, by the shape and then by the arrow that led to it; without any the app can't show.
    private func inFileOrder(_ items: [FormulaItem]) -> [FormulaItem] {
        let topology = file.topology
        guard items.count > 1 else { return items.filter { topology.shape($0.shape) != nil } }
        let keyed: [(key: [Int], via: [Int], item: FormulaItem)] = items.compactMap { item in
            topology.fileOrderKey(of: item.shape).map { ($0, item.via.flatMap { topology.fileOrderKey(of: $0) } ?? [], item) }
        }
        return keyed.sorted { $0.key == $1.key ? $0.via.lexicographicallyPrecedes($1.via) : $0.key.lexicographicallyPrecedes($1.key) }.map(\.item)
    }

    /// Each once, in file order; without any the app can't show.
    func inFileOrder(_ ids: [ShapeID]) -> [ShapeID] { inFileOrder(Set(ids).map { FormulaItem($0) }).map(\.shape) }

    /// Two lists that are each in file order, as one.
    private func merged(_ many: [ShapeID], _ few: [ShapeID]) -> [ShapeID] {
        let topology = file.topology
        var merged = many
        for id in few {
            guard let key = topology.fileOrderKey(of: id) else { continue }
            var low = 0, high = merged.count
            while low < high {
                let middle = (low + high) / 2
                if let other = topology.fileOrderKey(of: merged[middle]), other.lexicographicallyPrecedes(key) { low = middle + 1 } else { high = middle }
            }
            merged.insert(id, at: low)
        }
        return merged
    }
}

extension KnownList.Reads {
    /// What a plan goes by of shapes.
    init(_ plan: QueryPlanReads) {
        // What a shape is called is worked out of its record alone.
        records = plan.records || plan.names
        types = plan.everyType ? nil : plan.edgeTypes ?? []
        places = plan.containment
        boxes = plan.box
        ends = plan.presence
        namesInValues = plan.namesInValues
    }
}

extension FormulaProblem {
    /// A query in braces that can't be asked: a slip in the formula that holds it, at its place in the query.
    init(query error: QueryError, hint: String? = nil) {
        self.init(.slip, short: "doesn’t read", message: error.message, hint: hint, range: error.span.map { $0.offset ..< $0.offset + max($0.length, 0) })
    }
}
