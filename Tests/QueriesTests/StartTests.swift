import Canvas
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// Where a compound starts: from the word anchored at a word bound per request (`:scope`,
// `:scope-start`, `:scope-end`), from an edge word with few anchors, or from the places a containment
// word names. Where it starts never changes what it matches: random files
// (places in places, boards of pockets, links with free ends, stand-ins) asked random compounds, each
// of many shapes, in both edge views, in one batch, are compared with testing every shape one at a
// time, from Topology's own edges and containment.

struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func below(_ count: Int) -> Int { Int.random(in: 0..<count, using: &self) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
}

/// A random file: shapes on the top board and on the boards of pockets, some in corrals (which nest),
/// links between any of them (some with an end free), and proxies standing for chores that links end
/// at. The harness, and every shape in it.
@MainActor private func randomFile(seed: UInt64) throws -> (harness: EditorHarness, shapes: [ShapeID], kinds: [ShapeID: String]) {
    var dice = Dice(state: seed)
    var next = 0
    var boards: [ShapeID?: [AnyShapeRecord]] = [nil: []]
    var chores: [ShapeID] = [], every: [ShapeID] = [], kinds: [ShapeID: String] = [:]
    func fresh() -> ShapeID {
        next += 1
        every.append(id(next))
        return id(next)
    }
    func fill(_ owner: ShapeID?, depth: Int) {
        var corrals: [ShapeID] = []
        for _ in 0..<(4 + dice.below(6)) {
            let n = fresh()
            let holder = !corrals.isEmpty && dice.chance(55) ? corrals[dice.below(corrals.count)] : nil
            var record: AnyShapeRecord
            switch dice.below(10) {
            case 6, 7:
                record = corral(n)
                corrals.append(n)
            case 8 where depth < 2, 9 where depth < 2:
                record = pocket(n)
            default:
                record = chore(n)
                chores.append(n)
            }
            kinds[n] = record.kind.rawValue
            if let holder { record = held(record, in: holder) }
            boards[owner, default: []].append(record)
            if record.kind == Pocket.kind {
                boards[n] = []
                fill(n, depth: depth + 1)
            }
        }
    }
    fill(nil, depth: 0)
    for _ in 0..<3 {
        let n = fresh()
        kinds[n] = Proxy.kind.rawValue
        boards[nil, default: []].append(proxy(n, [chores[dice.below(chores.count)]]))
    }
    let ends = every
    let owners = Array(boards.keys)
    for _ in 0..<(every.count / 2) {
        let n = fresh()
        func end() -> ShapeID? { dice.chance(8) ? nil : ends[dice.below(ends.count)] }
        var record = AnyShapeRecord(ShapeRecord(id: n, Link(from: end(), to: end())))
        kinds[n] = Link.kind.rawValue
        record[Grade.self] = [nil, .hot, .loose][dice.below(3)]
        boards[owners[dice.below(owners.count)], default: []].append(record)
    }
    let children = Dictionary(uniqueKeysWithValues: boards.compactMap { owner, shapes in owner.map { ($0, CanvasDocument(shapes: shapes)) } })
    let file = CanvasFile(root: CanvasDocument(shapes: boards[nil] ?? []), children: children)
    let h = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin(), StandInsPlugin()]), file: file)
    return (h, every, kinds)
}

/// Every shape of a file, tested one at a time: what a selector matches for the shape a request is
/// bound to.
private struct Reference {
    let shapes: [ShapeID]
    let kinds: [ShapeID: String]
    let topology: TopologySnapshot
    let scope: ShapeID?

    func inside(_ places: Set<ShapeID>) -> Set<ShapeID> {
        Set(shapes.filter { !places.isDisjoint(with: topology.ancestors(of: $0)) })
    }

    func inside(directly places: Set<ShapeID>) -> Set<ShapeID> {
        Set(shapes.filter { topology.ancestors(of: $0).first.map(places.contains) ?? false })
    }

    /// What a shape holds something that matches: the shapes each match is inside, or directly inside.
    func holders(of matches: Set<ShapeID>, directly: Bool) -> Set<ShapeID> {
        Set(matches.flatMap { directly ? Array(topology.ancestors(of: $0).prefix(1)) : topology.ancestors(of: $0) })
    }

    /// Shapes with an edge of these types (nil: any) to or from an anchor, as `direction` reads it from them.
    func edge(_ direction: EdgeDirection, _ anchors: Set<ShapeID>, types: Set<EdgeTypeID>? = nil) -> Set<ShapeID> {
        Set(shapes.filter { shape in
            topology.edges(of: shape, direction).contains { edge in
                guard types?.contains(edge.type) ?? true else { return false }
                return switch direction {
                case .outgoing: anchors.contains(edge.target)
                case .incoming: anchors.contains(edge.source)
                case .either: anchors.contains(edge.source == shape ? edge.target : edge.source)
                }
            }
        })
    }

    /// Shapes that a path of one edge or more, each read as `direction` says from the shape, leads from to an anchor: steps of
    /// `edge` until none is new.
    func path(_ direction: EdgeDirection, _ anchors: Set<ShapeID>) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        while true {
            let next = found.union(edge(direction, anchors.union(found)))
            if next == found { return found }
            found = next
        }
    }

    /// Shapes joined to an anchor other than themselves, whichever way the edges run.
    func joined(to anchors: Set<ShapeID>) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        for anchor in anchors { found.formUnion(path(.either, [anchor]).subtracting([anchor])) }
        return found
    }

    /// Shapes that carry a connection that starts or ends at an anchor.
    func carried(startingAt anchors: Set<ShapeID>?, endingAt targets: Set<ShapeID>?, types: Set<EdgeTypeID>? = nil) -> Set<ShapeID> {
        Set(shapes.filter { shape in
            topology.edges(carriedBy: shape).contains { edge in
                edge.isConnection && (types?.contains(edge.type) ?? true) && (anchors?.contains(edge.source) ?? true) && (targets?.contains(edge.target) ?? true)
            }
        })
    }

    /// The ends of the connections the anchors carry.
    func ends(of anchors: Set<ShapeID>, start: Bool, types: Set<EdgeTypeID>? = nil) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        for anchor in anchors {
            for edge in topology.edges(carriedBy: anchor) where edge.isConnection && (types?.contains(edge.type) ?? true) { found.insert(start ? edge.source : edge.target) }
        }
        return found
    }
}

/// A selector as written, and what it matches.
private struct Selector {
    let text: String
    let matches: (Reference) -> Set<ShapeID>
}

private let allKinds = ["chore", "pocket", "corral", "link", "proxy"]
private let edgeWords = [":edge-to", ":edge-from", ":connected-to", ":starts-at", ":ends-at", ":start-of", ":end-of"]
/// Edge types as an edge word's last part takes them, and those each admits: a type takes in those under it.
private let edgeTypes: [(text: String, types: Set<EdgeTypeID>?)] = [("", nil), ("", nil), (", wire", [WireEdge.id, HotWireEdge.id]), (", only wire", [WireEdge.id]),
                                                                    (", hot-wire", [HotWireEdge.id])]

private func scopeWord(_ dice: inout Dice) -> Selector {
    switch dice.below(4) {
    case 0, 1: Selector(text: ":scope") { reference in reference.scope.map { [$0] } ?? [] }
    case 2: Selector(text: ":scope-start") { reference in reference.scope.map { reference.ends(of: [$0], start: true) } ?? [] }
    default: Selector(text: ":scope-end") { reference in reference.scope.map { reference.ends(of: [$0], start: false) } ?? [] }
    }
}

/// A selector with a head: what stands after `>` or a space is written with one.
private func starred(_ text: String) -> String { text.hasPrefix(":") || text.hasPrefix("[") ? "*" + text : text }

/// A compound; `container`: it stands where a place goes, so its kind, if it has one, may hold shapes; `headed`: it follows a
/// space or `>`, where a head is written.
private func compound(_ dice: inout Dice, depth: Int, container: Bool, scoped: Bool, headed: Bool = false) -> Selector {
    var head = container ? ["pocket", "corral", "*", ""][dice.below(4)] : (allKinds + ["*", "", ""])[dice.below(allKinds.count + 3)]
    var written: [String] = [], filters: [(Reference) -> Set<ShapeID>] = []
    func add(_ test: Selector) {
        written.append(test.text)
        filters.append(test.matches)
    }
    for _ in 0..<(depth > 0 ? dice.below(3) : dice.below(2)) {
        if scoped, dice.chance(depth > 0 ? 25 : 70) {
            let word = scopeWord(&dice)
            add(word)
            continue
        }
        guard depth > 0 else { continue }
        func inner(_ container: Bool) -> Selector {
            scoped && dice.chance(55) ? scopeWord(&dice) : compound(&dice, depth: depth - 1, container: container, scoped: scoped)
        }
        /// One selector, or two with a comma between.
        func list() -> Selector {
            let first = inner(false)
            guard dice.chance(40) else { return first }
            let second = inner(false)
            return Selector(text: "\(first.text), \(second.text)") { first.matches($0).union(second.matches($0)) }
        }
        switch dice.below(container ? 8 : 9) {
        case 0:
            let sub = list()
            add(Selector(text: ":not(\(sub.text))") { reference in Set(reference.shapes).subtracting(sub.matches(reference)) })
        case 8:
            let sub = list()
            add(Selector(text: ":is(\(sub.text))", matches: sub.matches))
        case 4:
            // What holds no shapes is refused where it would have to.
            guard ["pocket", "corral", "*", ""].contains(head) else { continue }
            let sub = inner(false), child = dice.chance(50)
            add(Selector(text: child ? ":has(> \(starred(sub.text)))" : ":has(\(sub.text))") { reference in reference.holders(of: sub.matches(reference), directly: child) })
        case 5:
            let sub = inner(false)
            switch dice.below(3) {
            case 0: add(Selector(text: ":downstream-of(\(sub.text))") { $0.path(.incoming, sub.matches($0)) })
            case 1: add(Selector(text: ":upstream-of(\(sub.text))") { $0.path(.outgoing, sub.matches($0)) })
            default: add(Selector(text: ":component-of(\(sub.text))") { $0.joined(to: sub.matches($0)) })
            }
        case 6:
            let one = inner(false), other = inner(false)
            add(Selector(text: ":between(\(one.text), \(other.text))") { reference in
                let a = one.matches(reference), b = other.matches(reference)
                return reference.carried(startingAt: a, endingAt: b).union(reference.carried(startingAt: b, endingAt: a))
            })
        case 7:
            add(Selector(text: ":top-level") { reference in Set(reference.shapes.filter { reference.topology.ancestors(of: $0).isEmpty }) })
        case 2:
            let sub = inner(true)
            add(Selector(text: ":inside(\(sub.text))") { reference in reference.inside(sub.matches(reference)) })
        default:
            let sub = inner(false), word = edgeWords[dice.below(edgeWords.count)], (said, types) = edgeTypes[dice.below(edgeTypes.count)]
            add(Selector(text: "\(word)(\(sub.text)\(said))") { reference in
                let anchors = sub.matches(reference)
                switch word {
                case ":edge-to": return reference.edge(.outgoing, anchors, types: types)
                case ":edge-from": return reference.edge(.incoming, anchors, types: types)
                case ":connected-to": return reference.edge(.either, anchors, types: types)
                case ":starts-at": return reference.carried(startingAt: anchors, endingAt: nil, types: types)
                case ":ends-at": return reference.carried(startingAt: nil, endingAt: anchors, types: types)
                case ":start-of": return reference.ends(of: anchors, start: true, types: types)
                default: return reference.ends(of: anchors, start: false, types: types)
                }
            })
        }
    }
    if head.isEmpty, written.isEmpty || headed { head = "*" }
    let kind = allKinds.contains(head) ? head : nil
    return Selector(text: head + written.joined()) { reference in
        var found = Set(reference.shapes.filter { shape in kind.map { reference.kinds[shape] == $0 } ?? true })
        for filter in filters { found.formIntersection(filter(reference)) }
        return found
    }
}

/// A compound, or two of them with a space or `>` between.
private func selector(_ dice: inout Dice, scoped: Bool) -> Selector {
    if dice.chance(12) {
        let first = related(&dice, scoped: scoped), second = related(&dice, scoped: scoped)
        return Selector(text: "\(first.text), \(second.text)") { first.matches($0).union(second.matches($0)) }
    }
    return related(&dice, scoped: scoped)
}

private func related(_ dice: inout Dice, scoped: Bool) -> Selector {
    guard dice.chance(60) else { return compound(&dice, depth: 2, container: false, scoped: scoped) }
    let place = scoped && dice.chance(65) ? scopeWord(&dice) : compound(&dice, depth: 1, container: true, scoped: scoped)
    let inner = compound(&dice, depth: 1, container: false, scoped: scoped, headed: true)
    if dice.chance(20) {
        // Three in a row: what is in the middle is a place, found from the first, for the last.
        let middle = compound(&dice, depth: 1, container: true, scoped: scoped, headed: true), child = dice.chance(50)
        return Selector(text: "\(place.text) \(child ? "> " : "")\(middle.text) > \(inner.text)") { reference in
            let outer = place.matches(reference)
            let places = middle.matches(reference).intersection(child ? reference.inside(directly: outer) : reference.inside(outer))
            return inner.matches(reference).intersection(reference.inside(directly: places))
        }
    }
    if dice.chance(50) {
        return Selector(text: "\(place.text) > \(inner.text)") { reference in
            inner.matches(reference).intersection(reference.inside(directly: place.matches(reference)))
        }
    }
    return Selector(text: "\(place.text) \(inner.text)") { reference in
        inner.matches(reference).intersection(reference.inside(place.matches(reference)))
    }
}

/// A random query, written, over the kinds of `randomFile`: the same compounds the suite below tests against testing every
/// shape one at a time, with words bound per request where `scoped`.
func randomQuery(_ dice: inout Dice, scoped: Bool) -> String { selector(&dice, scoped: scoped).text }

@MainActor let startTests = Suite("Where a compound starts", [
    test("random compounds with words bound per request, containment and edge words match what testing every shape one at a time does, each of many shapes, in one batch") {
        var starts = (anchors: 0, places: 0)
        for seed in [1, 2, 3, 4, 5, 6, 7, 8] as [UInt64] {
            let (h, shapes, kinds) = try randomFile(seed: seed)
            let queries = try require(h.editor.queries)
            let topology = try require(h.editor.topology)
            var dice = Dice(state: seed &* 7919)
            var requests: [QueryMatchRequest] = [], expected: [Set<ShapeID>] = [], said: [String] = []
            let views: [EdgeView] = [.resolved, .literal]
            var texts: [(selector: Selector, scoped: Bool)] = []
            for _ in 0..<50 { texts.append((selector(&dice, scoped: true), true)) }
            for _ in 0..<10 { texts.append((selector(&dice, scoped: false), false)) }
            for (text, scoped) in texts {
                let scopes: [ShapeID?] = scoped ? (0..<10).map { _ in shapes[dice.below(shapes.count)] } : [nil]
                for scope in scopes {
                    let view = views[dice.below(views.count)]
                    requests.append(QueryMatchRequest(text.text, scope: scope, edges: view))
                    expected.append(text.matches(Reference(shapes: shapes, kinds: kinds, topology: topology.snapshot(view), scope: scope)))
                    said.append("seed \(seed): \(text.text) of \(scope.map { "\(shapes.firstIndex(of: $0)! + 1)" } ?? "nothing"), \(view)")
                }
            }
            #if DEBUG
            let before = (queries.seededFromAnchors, queries.seededFromPlaces)
            #endif
            let answers = try batched(requests, on: h)
            #if DEBUG
            starts.anchors += queries.seededFromAnchors - before.0
            starts.places += queries.seededFromPlaces - before.1
            #endif
            var answered = 0
            for (index, answer) in answers.enumerated() {
                guard let matches = found(answer) else {
                    expect(false, "\(said[index]) is refused: \(String(describing: refused(answer)))")
                    continue
                }
                expectEqual(Set(matches.ids), expected[index], said[index])
                expectEqual(matches.count, expected[index].count, said[index])
                answered += expected[index].isEmpty ? 0 : 1
            }
            expect(answered > requests.count / 10, "seed \(seed): enough of the queries find something to say anything (\(answered) of \(requests.count))")
            // What one request kept is not another's: asked alone, a request answers what it did in the batch.
            for index in stride(from: 0, to: requests.count, by: 17) {
                expectEqual(found(try batched([requests[index]], on: h)[0])?.ids, found(answers[index])?.ids, said[index])
            }
            expectEqual(queries.liveSnapshots, 0)
        }
        #if DEBUG
        expect(starts.anchors > 0, "some compounds started from an edge word's anchors")
        expect(starts.places > 0, "some compounds started from the places a containment word names")
        #endif
    },
    test("a compound anchored at the shape asked about starts there and walks no shape; a place that holds most of the file is not listed") {
        // 20 corrals of 10 chores each, and 800 more chores in none, on the top board; links from each corral's first chore to the next corral's.
        var shapes: [AnyShapeRecord] = []
        var next = 0
        func fresh() -> ShapeID { next += 1; return id(next) }
        var corrals: [ShapeID] = [], firsts: [ShapeID] = []
        for _ in 0..<20 {
            let place = fresh()
            corrals.append(place)
            shapes.append(corral(place))
            for index in 0..<10 {
                let member = fresh()
                if index == 0 { firsts.append(member) }
                shapes.append(held(chore(member), in: place))
            }
        }
        for _ in 0..<800 { shapes.append(chore(fresh())) }
        let crowded = fresh()
        shapes.append(corral(crowded))
        for _ in 0..<2_000 { shapes.append(held(chore(fresh()), in: crowded)) }
        for index in 0..<19 { shapes.append(link(fresh(), firsts[index], corrals[index + 1])) }
        let h = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin()]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
        let queries = try require(h.editor.queries)
        @MainActor func ask(_ text: String, of scopes: [ShapeID]) throws -> [Set<ShapeID>] {
            try batched(scopes.map { QueryMatchRequest(text, scope: $0) }, on: h).map { Set(found($0)?.ids ?? []) }
        }
        func children(_ index: Int) -> Set<ShapeID> { Set(shapes.filter { $0.container == corrals[index] }.map(\.id)) }
        #if DEBUG
        var walks = queries.universeWalks, places = queries.seededFromPlaces, anchors = queries.seededFromAnchors
        @MainActor func started() -> (walks: Int, places: Int, anchors: Int) {
            defer { (walks, places, anchors) = (queries.universeWalks, queries.seededFromPlaces, queries.seededFromAnchors) }
            return (queries.universeWalks - walks, queries.seededFromPlaces - places, queries.seededFromAnchors - anchors)
        }
        #endif
        for text in [":scope > chore", "chore:inside(:scope)", ":scope chore", "chore:inside(:scope):not(:scope)"] {
            expectEqual(try ask(text, of: [corrals[3], corrals[7]]), [children(3), children(7)], text)
            #if DEBUG
            let counts = started()
            expectEqual(counts.walks, 0, "\(text): no walk of every shape")
            expectEqual(counts.places, 2, "\(text): each request started from what the place holds")
            #endif
        }
        // Many frames and many chores in each: a batch asks each of the twenty, and none is a walk of every shape for each.
        let each = try ask("chore:inside(:scope)", of: corrals)
        expectEqual(each, (0..<20).map(children))
        // A place that holds more than half the file is tested, not listed.
        _ = started()
        expectEqual(try ask(":scope > chore", of: [crowded]).map(\.count), [2_000])
        #if DEBUG
        let crowd = started()
        expectEqual(crowd.places, 0, "a place that holds most shapes does not start the compound")
        #endif
        // An edge word anchored at the shape asked about goes first, ahead of a word that would list every shape it matches.
        expectEqual(try ask("link:ends-at(:scope):not(:inside(*))", of: [corrals[5]]).map(\.count), [1])
        #if DEBUG
        let edge = started()
        expectEqual(edge.walks, 1, "the walk is the kind's, once")
        expect(edge.anchors > 0, "the compound starts at the edge")
        #endif
        // Without a word bound per request, a containment word whose places are few starts it.
        let some = ":is(#\(corrals[0].rawValue.uuidString), #\(corrals[1].rawValue.uuidString)) > chore"
        expectEqual(try matchedCount(some, on: h), 20)
        #if DEBUG
        expect(started().places > 0, "\(some) starts from what the two corrals hold")
        #endif
    },
    test("what a node that mentions no word bound per request matched is kept across the requests of a batch, and not across plans or views") {
        let heavy = Tally()
        let h = try EditorHarness(plugins: queryPlugins(words: false, more: [wordsPlugin(heavy: heavy), shoutsPlugin()]),
                                  file: CanvasFile(root: CanvasDocument(shapes: (1...6).map { chore(id($0), Chore(unit, estimate: $0 * 2)) } + [
                                      link(id(11), id(1), id(2)), link(id(12), id(2), id(3)), link(id(13), id(3), id(4)), link(id(14), id(4), id(5)),
                                      link(id(15), id(5), id(6)), link(id(16), id(6), id(1))])))
        let text = "chore:edge-to(chore:heavy):not(:scope)"
        let requests = (1...6).map { QueryMatchRequest(text, scope: id($0)) }
        let answers = try batched(requests, on: h)
        // Estimates 6, 8, 10 and 12 are heavy: chores 3 to 6, and chores 2 to 5 have an edge to one of them.
        for (index, answer) in answers.enumerated() {
            let expected = [2, 3, 4, 5].filter { $0 != index + 1 }
            expectEqual(found(answer)?.ids, expected.map(id), "of \(index + 1)")
        }
        #if DEBUG
        expectEqual(heavy.count, 6, "the word is asked of each chore once, for six requests")
        #endif
        let again = try batched(requests + requests.map { QueryMatchRequest(text, scope: $0.scope?.shape, edges: .literal) }, on: h)
        expectEqual(again.prefix(6).map { found($0)?.ids }, answers.map { found($0)?.ids })
        expectEqual(again.suffix(6).map { found($0)?.ids }, answers.map { found($0)?.ids })
        #if DEBUG
        expectEqual(heavy.count, 6 + 12, "asked again for each view of each batch")
        #endif
    },
])

@MainActor private func matchedCount(_ text: String, on h: EditorHarness) throws -> Int {
    try answer(text, on: h, properties: .none).count
}
