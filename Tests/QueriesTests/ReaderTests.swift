import Canvas
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// A reader: the file as it was taken up, asked a stored query for one shape at a time, each answer with what it went by
// (`QueryTerms.met`). These hold the named cases: what a reader of each query would expect an answer to have met, and which
// are wide. The seeded test that holds `met` to what it promises is `readsPropertyTests`.

// MARK: Asking

/// A reader on `h`'s editor.
@MainActor func takeUp(_ h: EditorHarness, edges: EdgeView = .resolved, file: StaticString = #fileID, line: UInt = #line) throws -> sending QueryReader {
    let queries = try require(h.editor.queries, file: file, line: line)
    do throws(QueryError) {
        return try queries.reader(edges: edges)
    } catch {
        expect(false, "no reader: \(error)", file: file, line: line)
        throw error
    }
}

/// The plan for a text, bound to a shape if `scope` says so.
@MainActor func planned(_ text: String, scope: Bool, in reader: QueryReader, file: StaticString = #fileID, line: UInt = #line) throws -> QueryPlan {
    switch reader.plan(text, binding: scope ? .scope : nil) {
    case .success(let made): return made
    case .failure(let error):
        expect(false, "\(text) is refused: \(error)", file: file, line: line)
        throw error
    }
}

/// What a text matches for `scope`, the main actor asked for what the reader said was missing; its refusal is thrown.
@MainActor func terms(_ text: String, of scope: ShapeID? = nil, in reader: QueryReader, file: StaticString = #fileID, line: UInt = #line) throws -> QueryTerms {
    let plan = try planned(text, scope: scope != nil, in: reader, file: file, line: line)
    return try terms(of: plan, scope, in: reader, file: file, line: line)
}

@MainActor func terms(of plan: QueryPlan, _ scope: ShapeID?, in reader: QueryReader, file: StaticString = #fileID, line: UInt = #line) throws -> QueryTerms {
    for _ in 0..<4 {
        do throws(QueryReaderStop) {
            return try reader.terms(of: plan, scope: scope)
        } catch {
            guard case .needsMain = error else { throw error }
            reader.answerNow()
        }
    }
    expect(false, "\(plan.text) still needs the main actor after it was asked", file: file, line: line)
    throw QueryReaderStop.needsMain
}

/// What a text matches with the shapes its titles are kept with.
@MainActor func found(_ text: String, _ names: [String: ShapeID], in reader: QueryReader) throws -> [ShapeID] {
    let plan = try reader.plan(text, names: names, binding: nil).get()
    let answer = try terms(of: plan, nil, in: reader)
    return answer.ids
}

/// Why the names in a text are refused, with no shape to ask it of; nil where they are not.
@MainActor func refusedName(_ text: String, _ names: [String: ShapeID] = [:], scope: Bool = false, in reader: QueryReader) throws -> QueryError.Reason? {
    let plan = try reader.plan(text, names: names, binding: scope ? .scope : nil).get()
    do throws(QueryReaderStop) {
        try reader.check(plan)
        return nil
    } catch {
        guard case .refused(let refusal) = error else { throw error }
        return refusal.reason
    }
}

/// Chores 1 "Placed by", then `customers` of them "Customer k", then `orders` "Order k", and for each order a link from it to
/// customer `k % customers`, which the kin of the file say descends from "Placed by".
@MainActor func ordered(customers: Int, orders: Int) throws -> (h: EditorHarness, customers: [ShapeID], orders: [ShapeID], links: [ShapeID]) {
    var shapes: [AnyShapeRecord] = [chore(id(1), caption: "Placed by")]
    let customerIDs = (0..<customers).map { id(2 + $0) }, orderIDs = (0..<orders).map { id(2 + customers + $0) }
    let linkIDs = (0..<orders).map { id(2 + customers + orders + $0) }
    for (index, customer) in customerIDs.enumerated() { shapes.append(chore(customer, caption: "Customer \(index)")) }
    for (index, order) in orderIDs.enumerated() { shapes.append(chore(order, caption: "Order \(index)")) }
    for (index, made) in linkIDs.enumerated() { shapes.append(link(made, orderIDs[index], customerIDs[index % customers])) }
    let h = try EditorHarness(plugins: queryPlugins(more: [kinPlugin()]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
    try require(h.editor.service(Kin.self)).parents = Dictionary(uniqueKeysWithValues: linkIDs.map { ($0, [id(1)]) })
    return (h, customerIDs, orderIDs, linkIDs)
}

/// Chores 1 "Alpha" to 5 "Eve", a wire from each to the next (11 to 14), and a loose end: chore 6 "Fay", with no wire.
@MainActor func chained() throws -> EditorHarness {
    let names = ["Alpha", "Bea", "Cat", "Dan", "Eve", "Fay"]
    let shapes = names.enumerated().map { chore(id($0.offset + 1), caption: $0.element) } + (1...4).map { link(id(10 + $0), id($0), id($0 + 1)) }
    return try EditorHarness(plugins: queryPlugins(more: [kinPlugin(), readerWordsPlugin()]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
}

/// `:namesake` (another shape has its caption): a word whose `prepare` reads every shape of the file, and no fact.
func namesakePlugin() -> Contributor {
    Contributor(id: "namesakes") { registrar in
        registrar.queryPseudoClass("namesake", "another shape has its caption", example: ":namesake", reads: .file,
                                   prepare: { (file: QueryFilePreparation) -> Set<String> in
                                       var seen: Set<String> = [], twice: Set<String> = []
                                       file.snapshot.forEachShape(inFileOrder: { record, _ in
                                           if let caption = record[Caption.self], !seen.insert(caption).inserted { twice.insert(caption) }
                                       })
                                       return twice
                                   },
                                   matches: { shape, twice in shape.record[Caption.self].map(twice.contains) == true ? .yes : .no })
    }
}

@MainActor let readerTests = Suite("A reader", [
    test("what a connection ends at is met with it, as it reads and as it is drawn: a stand-in retargeted is told by the ends alone") {
        // Chores 1 "Alpha", 2 "Beta", 3 "Gamma"; proxy 5 stands for 1, lens 6 for nothing yet; links 7 (3 to 5), 8 (3 to 6), 10 (5 to 6).
        let h = try relay(more: [readerWordsPlugin()])
        let reader = try takeUp(h)
        let into = try terms(#"#\#(uuid(7)):ends-at(:is("Alpha", "Beta"))"#, in: reader)
        expectEqual(into.ids, [id(7)])
        expectEqual(Set(into.met), ids([7, 3, 1, 5]), "the link, its ends, and the proxy it is drawn to")
        let end = try terms(":end-of(#\(uuid(7)))", in: reader)
        expectEqual(end.ids, [id(1)])
        expectEqual(Set(end.met), ids([7, 3, 1, 5]))
        let waiting = try terms(#"#\#(uuid(8)):ends-at(:is("Alpha", "Beta"))"#, in: reader)
        expectEqual(waiting.ids, [])
        expectEqual(Set(waiting.met), ids([8, 3, 6]), "the lens a link is drawn to while nothing is provided for it")
        expectEqual(Set(try terms("#\(uuid(8)):dangling", in: reader).met), ids([8, 3, 6]))
        let lopsided = try terms("#\(uuid(9)):uneven", in: reader)
        expectEqual(Set(lopsided.met), ids([9, 3, 1]), "a word is handed the link's edges, and may read the records at their ends")
        // A change no shape of the file is written for: the lens is told what it stands for. Its ends are what Topology tells.
        var ends: Set<ShapeID> = []
        let topology = try require(h.editor.topology)
        let following = topology.follow { ends.formUnion($0.touched) }
        defer { following.cancel() }
        topology.provide([id(6): provided("q", [id(2)])])
        expect(!ends.contains(id(8)), "what carries an edge is never among them")
        expect(!ends.isDisjoint(with: waiting.met))
        expectEqual(try terms(#"#\#(uuid(8)):ends-at(:is("Alpha", "Beta"))"#, in: try takeUp(h)).ids, [id(8)])
    },
    test("a shape a word's seeds leave out is met: it may come to be one by its own record") {
        let h = try chained()
        let before = try terms(#""Cat":hefty"#, in: try takeUp(h))
        expectEqual(before.ids, [])
        expectEqual(before.met, [id(3)], "Cat, which is no seed")
        estimate(3, 9, on: h)
        let reader = try takeUp(h)
        let after = try terms(#""Cat":hefty"#, in: reader)
        expectEqual(after.ids, [id(3)])
        expect(!reader.factMarks(of: try planned(#""Cat":hefty"#, scope: false, in: reader)).moved(since: before.facts), "and its fact's revision says nothing of it")
    },
    test("a container a record names that is no shape is met: one may come with its id") {
        let shapes = [chore(id(1), caption: "Alpha"), held(chore(id(2), caption: "Beta"), in: id(9)), corral(id(3), caption: "Yard")]
        let h = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin()]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
        let reader = try takeUp(h)
        let top = try terms(":scope:top-level", of: id(2), in: reader), inside = try terms(#":scope:inside("Yard")"#, of: id(2), in: reader)
        expectEqual(top.ids, [id(2)])
        expectEqual(Set(top.met), ids([2, 9]))
        expectEqual(inside.ids, [])
        expectEqual(Set(inside.met), ids([2, 9, 3]))
        h.editor.transact("Add") { $0.insert(corral(id(9), caption: "Pen")) }
        expectEqual(try terms(":scope:top-level", of: id(2), in: try takeUp(h)).ids, [])
    },
    test("what keeps a text from being refused is met, though the answer reads nothing of it") {
        let h = try yard()
        let reader = try takeUp(h)
        // Nothing has an edge to chore 8, so what is in the corral is never asked.
        let text = #"chore:edge-to(:scope):inside("Pen")"#
        let before = try terms(text, of: id(8), in: reader)
        expectEqual(before.ids, [])
        expectEqual(Set(before.met), ids([8, 5]), "the shape it is asked of, and the corral its title stands for")
        h.editor.transact("Turn") { $0.turn(id(5), into: Chore(unit)) }
        do {
            _ = try terms(text, of: id(8), in: try takeUp(h))
            expect(false, "no shape titled Pen holds shapes now")
        } catch {
            guard case QueryReaderStop.refused(let refusal) = error else { return expect(false, "\(error)") }
            expectEqual(refusal.reason, .cannotContain)
        }
    },
    test("two words that took one fact at two times are marked each with its own") {
        let h = try chained()
        let gifts = try require(h.editor.service(Gifts.self))
        gifts.given = [id(2)]
        let first = try takeUp(h)
        // `:gifted` took the fact as the reader was made; each `:starts` takes it as it is prepared, after it moved.
        gifts.given = [id(3)]
        let text = #"chore:gifted:not(:starts("X")):not(:starts("Y")):not(:starts("Z")), chore:gifted:starts("W")"#
        let stale = try terms(text, in: first)
        expectEqual(stale.ids, [id(2)], "as the fact was when each took it")
        let second = try takeUp(h)
        let fresh = try terms(text, in: second)
        expectEqual(fresh.ids, [id(3)])
        expect(second.factMarks(of: try planned(text, scope: false, in: second)).moved(since: stale.facts), "one of its words went by the fact as it was before")
        expect(!second.factMarks(of: try planned(text, scope: false, in: second)).moved(since: fresh.facts))
    },
    test("a word whose `prepare` reads the file's shapes themselves counts as moved each time: for a reader, and for a standing query") {
        let h = try shelf(more: [namesakePlugin()])
        let text = "chore:namesake"
        let query = try standing(text, on: h)
        defer { query.stop() }
        let before = try terms(text, in: try takeUp(h))
        expectEqual(before.ids, [])
        expectEqual(query.matches, [])
        h.editor.transact("Rename") { $0.update(inFile: id(11)) { $0[Caption.self] = "Alpha" } }
        let later = try takeUp(h)
        expect(later.factMarks(of: try planned(text, scope: false, in: later)).moved(since: before.facts))
        expectEqual(try terms(text, in: later).ids, [id(1), id(11)])
        settle(query)
        expectEqual(query.matches, ids([1, 11]), "Alpha, which no commit wrote, too")
    },
    test("a cancelled task is told so by every call, so a loop that asks for what is missing ends") {
        let h = try shelf()
        let calls = try awaitResult {
            let reader = try takeUp(h)
            let task = Task { @MainActor in
                withUnsafeCurrentTask { $0?.cancel() }
                for call in 1...5 {
                    do throws(QueryReaderStop) {
                        _ = try reader.names(of: [id(22)])
                        return call
                    } catch {
                        guard case .needsMain = error else { return call }
                        reader.answerNow()
                    }
                }
                return .max
            }
            return await task.value
        }
        expectEqual(calls, 1)
    },
    test("a relationship's row, the orders a customer placed, meets the customer, the arrows to it and what they start at, and is not wide") {
        let world = try ordered(customers: 5, orders: 20)
        let reader = try takeUp(world.h)
        let text = #":start-of(link:kin-of("Placed by"):ends-at(:scope))"#
        for (index, customer) in world.customers.enumerated() {
            let found = try terms(text, of: customer, in: reader)
            let mine = stride(from: index, to: 20, by: 5).map { world.orders[$0] }
            expectEqual(found.ids, mine, "the orders customer \(index) placed, in file order")
            expect(!found.isWide, "not wide")
            expectEqual(Set(found.met), Set([customer] + stride(from: index, to: 20, by: 5).map { world.links[$0] } + mine),
                        "the customer, the arrows to it and what they start at")
        }
        #if DEBUG
        expectEqual(reader.universeWalks, 1, "the names every shape answers to, read once, not for each customer")
        #endif
        let reads = try planned(text, scope: true, in: reader).reads
        expectEqual(reads.titles, ["Placed by"], "what its title anchor goes by is the names")
        expect(!reads.names && !reads.containment)
        expectEqual(reads.facts.count, 1, "and its word's facts")
        expect(!reads.everyShape)
    },
    test(":scope > chore, chore:inside(:scope) and the word of a file's fact inside it meet the place and what it holds, and are not wide") {
        // The yard, and chores beside it, so that no place holds more than half the shapes (a place that does is tested, not listed).
        let yard = Yard().file
        let beside = CanvasFile(root: CanvasDocument(shapes: yard.root.shapes + (100..<130).map { chore(id($0)) }), children: yard.children)
        let h = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin(), kinPlugin()]), file: beside)
        try require(h.editor.service(Kin.self)).parents = [id(6): [id(9)], id(16): [id(9)], id(8): [id(1)]]
        let reader = try takeUp(h)
        // Pen (5) holds chore 6, corral 7 (holding chore 8) and pocket 2, on whose board are corral 15 (holding chore 16), pocket 12 and
        // chore 11, and on pocket 12's board, chore 21.
        let held = try terms(":scope > chore", of: id(5), in: reader)
        expectEqual(held.ids, [id(6)])
        expectEqual(Set(held.met), [id(5), id(6), id(7), id(2)], "the place, and what it directly holds, each tested")
        let inside = try terms("chore:inside(:scope)", of: id(5), in: reader)
        expectEqual(inside.ids, [id(6), id(8), id(16), id(21), id(11)])
        expectEqual(Set(inside.met), [id(5), id(6), id(7), id(8), id(2), id(15), id(16), id(12), id(21), id(11)], "the place, and everything inside it")
        let ofNine = try terms(#"chore:kin-of(#\#(uuid(9))):inside(:scope)"#, of: id(5), in: reader)
        expectEqual(ofNine.ids, [id(6), id(16)])
        expect(!ofNine.isWide && !inside.isWide && !held.isWide)
        expect(ofNine.met.contains(id(9)) && !ofNine.met.contains(id(1)), "the shape it is asked of, which is read to be there, and not what descends from another: the fact's")
        #if DEBUG
        expectEqual(reader.universeWalks, 0, "no walk of every shape")
        #endif
        let empty = try terms("chore:inside(:scope)", of: id(9), in: reader)
        expectEqual(empty.ids, [])
        expectEqual(empty.met, [id(9)], "a shape that holds nothing, which is read to find that out")
    },
    test(":edge-to(:scope), :downstream-of(:scope) and the ends of a connection meet the shapes whose edges were listed, even when there are none") {
        let h = try chained()
        let reader = try takeUp(h)
        let into = try terms("chore:edge-to(:scope)", of: id(3), in: reader)
        expectEqual(into.ids, [id(2)])
        expectEqual(Set(into.met), [id(3), id(2)], "the shape whose edges were listed and the one it found")
        let none = try terms("chore:edge-to(:scope)", of: id(6), in: reader)
        expectEqual(none.ids, [])
        expectEqual(none.met, [id(6)], "a shape with no edges is one whose edges were listed")
        let down = try terms("chore:downstream-of(:scope)", of: id(3), in: reader)
        expectEqual(down.ids, [id(4), id(5)])
        expectEqual(Set(down.met), [id(3), id(4), id(5)], "each shape stepped from, and each it reached: not the shapes before it")
        let end = try terms(":end-of(link:starts-at(:scope))", of: id(2), in: reader)
        expectEqual(end.ids, [id(3)])
        expectEqual(Set(end.met), [id(2), id(12), id(3)], "the shape, its arrow, and where it ends")
        for found in [into, none, down, end] { expect(!found.isWide) }
        #if DEBUG
        expectEqual(reader.universeWalks, 0, "a word that follows edges as far as they go, asked of the shape, starts from them: no walk of every shape")
        expect(reader.seededFromAnchors > 0)
        #endif
        expect(try planned("chore:downstream-of(:scope)", scope: true, in: reader).reads.everyType, "every edge type")
    },
    test("an edge is looked for at the end with fewer to read, and a shape that was only named is not one whose edges were") {
        // Chores 1 to 40 each wired to chore 100, 1 to 3 wired to by chore 101, and chore 102 wired to them all.
        let chores = (1...40).map { chore(id($0)) } + [chore(id(100)), chore(id(101)), chore(id(102))]
        let wires = (1...40).map { link(id(200 + $0), id($0), id(100)) } + (1...3).map { link(id(300 + $0), id(101), id($0)) } + (1...40).map { link(id(400 + $0), id(102), id($0)) }
        let h = try EditorHarness(plugins: queryPlugins(), file: CanvasFile(root: CanvasDocument(shapes: chores + wires)))
        let reader = try takeUp(h), hub = uuid(100), few = uuid(101)
        // More shapes to ask than the one named, and still fewer edges than come to it.
        let three = try terms(":edge-from(:scope):edge-to(#\(hub))", of: id(101), in: reader)
        expectEqual(three.ids, ids([1, 2, 3]).sorted { $0.description < $1.description })
        expectEqual(Set(three.met), ids([101, 1, 2, 3, 100]))
        expectEqual(Set(three.edged), ids([101, 1, 2, 3]), "what is wired to the hub besides moves nothing here")
        // The other way about: forty to ask, of one with three.
        let many = try terms(":edge-from(:scope):edge-from(#\(few))", of: id(102), in: reader)
        expectEqual(Set(many.ids), ids([1, 2, 3]))
        expectEqual(Set(many.edged), ids([102, 101]))
        expect(three.met.allSatisfy(Set(three.met).contains) && Set(three.edged).isSubset(of: Set(three.met)))
        // What an arrow carries is told by its ends, and the arrow itself by its record.
        let arrows = try terms("link:ends-at(#\(hub)):starts-at(:scope)", of: id(1), in: reader)
        expectEqual(arrows.ids, [id(201)])
        expect(Set(arrows.edged).contains(id(1)) && !arrows.edged.contains(id(201)))
    },
    test("a title head and an id head say what they go by: the names, and the id; a title meets no shape") {
        let h = try chained()
        let reader = try takeUp(h)
        let titled = try terms(#""Cat""#, in: reader)
        expectEqual(titled.ids, [id(3)])
        expect(!titled.isWide)
        expectEqual(titled.met, [], "no shape's record: the names of every shape, which the plan's reads say")
        let reads = try planned(#""Cat""#, scope: false, in: reader).reads
        expectEqual(reads.titles, ["Cat"])
        expect(!reads.everyShape)
        let byID = try terms("#\(uuid(3))", in: reader)
        expectEqual(byID.ids, [id(3)])
        expectEqual(byID.met, [id(3)])
        expectEqual(try planned("#\(uuid(3))", scope: false, in: reader).reads.ids, [id(3)])
        let around = try terms(#""Cat":edge-to(:scope)"#, of: id(4), in: reader)
        expectEqual(around.ids, [id(3)])
        expectEqual(Set(around.met), [id(4), id(3)])
        let both = try terms(#""Cat", "Dan""#, in: reader)
        expectEqual(both.ids, [id(3), id(4)])
    },
    test("what lists every shape is wide, says no shape, and is known to be by the plan") {
        let h = try chained()
        let reader = try takeUp(h)
        for (text, scoped, everyShape) in [("chore", false, true), ("[caption^=C]", false, true), ("chore:not(:scope)", true, true), (":top-level", false, true),
                                           ("*:not(chore:edge-to(:scope))", true, true), (":scope > chore", true, false), (#""Cat":not(:scope)"#, true, false)] as [(String, Bool, Bool)] {
            let plan = try planned(text, scope: scoped, in: reader)
            expectEqual(plan.reads.everyShape, everyShape, text)
            let found = try terms(of: plan, scoped ? id(2) : nil, in: reader)
            if everyShape {
                expect(found.isWide, "\(text) is wide")
                expectEqual(found.met, [], "\(text) says no shape")
            }
        }
        let many = try terms("chore", in: reader)
        expectEqual(many.ids.count, 6)
        // Past `QueryBudget.met` shapes met, it is wide too: a query that goes through them all.
        let long = try ordered(customers: 1, orders: QueryBudget.met + 10)
        let again = try takeUp(long.h)
        let reached = try terms("chore:edge-to(:scope)", of: long.customers[0], in: again)
        expect(reached.isWide, "a customer that \(QueryBudget.met + 10) orders have an edge to is more than \(QueryBudget.met) shapes met")
        expectEqual(reached.met, [])
        expectEqual(Set(reached.ids), Set(long.orders), "and the answer is as it is")
    },
    test("the facts a plan's words read are marked, and say when they moved; a word that can't say moves each time") {
        let h = try chained()
        let kin = try require(h.editor.service(Kin.self))
        kin.parents = [id(1): [id(2)]]
        let first = try takeUp(h)
        let text = #"chore:kin-of("Bea")"#, vague = #"chore:vaguely-kin-of("Bea")"#, plain = "chore:inside(:scope)"
        let marked = try terms(text, in: first), vaguely = try terms(vague, in: first), none = try terms(plain, of: id(2), in: first)
        expectEqual(marked.ids, [id(1)])
        let same = try takeUp(h)
        expect(!same.factMarks(of: try planned(text, scope: false, in: same)).moved(since: marked.facts), "as it was")
        expect(same.factMarks(of: try planned(vague, scope: false, in: same)).moved(since: vaguely.facts), "a fact that says nothing of how far it has come has moved")
        expect(!same.factMarks(of: try planned(plain, scope: true, in: same)).moved(since: none.facts), "a plan with no word reads no fact")
        kin.parents[id(3)] = [id(1)]
        let moved = try takeUp(h)
        expect(moved.factMarks(of: try planned(text, scope: false, in: moved)).moved(since: marked.facts), "the fact moved")
        expect(!moved.factMarks(of: try planned(plain, scope: true, in: moved)).moved(since: none.facts))
        expectEqual(try terms(text, in: moved).ids, [id(1), id(3)])
    },
    test("a derived name stops the reader for the main actor, noted together; answered, it goes on, now and from off the main actor") {
        let h = try shelf()
        let reader = try takeUp(h)
        let text = "tile[caption=Tiled]"
        let plan = try planned(text, scope: false, in: reader)
        do {
            _ = try reader.terms(of: plan, scope: nil)
            expect(false, "a derived name is the main actor's")
        } catch {
            guard case QueryReaderStop.needsMain = error else { return expect(false, "\(error)") }
        }
        reader.answerNow()
        #if DEBUG
        expectEqual(reader.derivedNamesAsked, 1, "the one tile, once")
        #endif
        let found = try reader.terms(of: plan, scope: nil)
        expectEqual(found.ids, [id(22)])
        expectEqual(try reader.name(of: id(1)), "Alpha")
        expectEqual(try reader.name(of: id(22)), "Tiled")
        expectEqual(try reader.names(of: [id(2), id(12), id(22)]), ["Pantry", nil, "Tiled"])
        expect(try planned(text, scope: false, in: reader).reads.names, "it reads a name")

        // Off the main actor, it asks for the main actor and waits for it.
        let named = try awaitResult {
            let away = try takeUp(h)
            return await namedOffMain(away, [id(22), id(1)])
        }
        expectEqual(named.names, ["Tiled", "Alpha"])
        expectEqual(named.stops, 1, "stopped once, for both")
        #if DEBUG
        expectEqual(named.asked, 1, "the one tile, once")
        #endif
    },
    test("a word that takes a text is prepared when a plan that has it is first asked, and the facts it took are marked") {
        let h = try chained()
        try require(h.editor.service(Gifts.self)).given = [id(2)]
        let first = try takeUp(h)
        let plan = try planned(#":starts("C")"#, scope: false, in: first)
        expectEqual(plan.reads.facts.count, 1)
        expectThrowsNeedsMain { _ = try first.terms(of: plan, scope: nil) }
        expectEqual(try terms(of: plan, nil, in: first).ids, [id(2), id(3)], "Cat, and Bea, who was given something")
        let marks = first.factMarks(of: plan)
        let other = try planned(#":starts("F")"#, scope: false, in: first)
        expectEqual(try terms(of: other, nil, in: first).ids, [id(2), id(6)], "each text is prepared of its own")
        try require(h.editor.service(Gifts.self)).given = []
        let later = try takeUp(h)
        let again = try planned(#":starts("C")"#, scope: false, in: later)
        expectEqual(try terms(of: again, nil, in: later).ids, [id(3)])
        expect(later.factMarks(of: again).moved(since: marks), "the fact its word took moved")
        expect(!first.factMarks(of: plan).moved(since: marks), "and a reader's own marks have not")
    },
    test("a text is refused as a query is, and a plan is made once for each text") {
        let h = try yard()
        let reader = try takeUp(h)
        @MainActor func refusal(_ text: String, scope: ShapeID? = nil, binding: Bool? = nil) -> QueryError? {
            switch reader.plan(text, binding: (binding ?? (scope != nil)) ? .scope : nil) {
            case .failure(let error): return error
            case .success(let plan):
                do { _ = try terms(of: plan, scope, in: reader) } catch let stop as QueryReaderStop {
                    if case .refused(let error) = stop { return error }
                } catch {}
                return nil
            }
        }
        expectEqual(refusal(":audited")?.reason, .unsupported, "a word that reads the editor can't be stored")
        expectEqual(refusal(":scope")?.reason, .unsupported, "a scope word with nothing to bind")
        expectEqual(refusal(#""Nobody""#)?.reason, .unknownTitle)
        expectEqual(refusal("#\(uuid(99))")?.reason, .unknownID)
        expectEqual(refusal("chor")?.reason, .unknownKind)
        expectEqual(refusal("chore:inside(:scope)", scope: id(99))?.reason, .unknownID, "a scope no shape has")
        expectEqual(refusal("chore:inside(:scope)", scope: id(5)), nil)
        expectEqual(refusal("chore", scope: nil, binding: true), nil)
        let one = reader.plan("chore:inside(:scope)", binding: .scope), two = reader.plan("chore:inside(:scope)", binding: .scope)
        expectEqual(try one.get().canonical, try two.get().canonical)
        expectEqual(refusal("chore:inside(:scope)", scope: nil, binding: false)?.reason, .unsupported, "bound to none, it is refused")
        expectEqual(try require(try? reader.plan("chore", binding: nil).get()).canonical, "chore")
    },
    test("a title kept with the shape it means is read as that shape, whatever it is called now, while it is in the file") {
        let h = try chained()
        let text = #"chore:edge-to("Cat")"#
        let reader = try takeUp(h)
        expectEqual(try found(text, [:], in: reader), [id(2)], "as written: what leads to Cat")
        expectEqual(try found(text, ["Cat": id(5)], in: reader), [id(4)], "kept for Eve: what leads to Eve")
        expectEqual(try found(text, ["Cat": id(99)], in: reader), [id(2)], "kept for a shape that isn't there: as written")
        expectEqual(try found(text, ["Dan": id(5)], in: reader), [id(2)], "a name the text doesn't hold")
        let kept = try reader.plan(text, names: ["Cat": id(5)], binding: nil).get()
        expectEqual(kept.reads.titles, [], "it goes by no name")
        expectEqual(kept.reads.ids, [id(5)], "but by the shape")
        expectEqual(try reader.plan(text, binding: nil).get().text, text, "a text with nothing kept is as it is written")

        h.editor.transact("Rename") { $0.update(id(3)) { $0[Caption.self] = "Lynx" } }
        let renamed = try takeUp(h)
        expectEqual(try found(text, ["Cat": id(3)], in: renamed), [id(2)], "the shape it meant, called something else now")
        h.editor.transact("Delete") { $0.delete([id(3)]) }
        let gone = try takeUp(h)
        expectEqual(try refusedName(text, ["Cat": id(3)], in: gone), .unknownTitle, "the shape is gone, and no other is called Cat")
        // One that can't stand where it is written is said as it was written, not by the id it is read by.
        let inside = gone.plan(#"chore:inside("Dan")"#, names: ["Dan": id(4)], binding: nil)
        expect({ if case .failure(let refusal) = inside { refusal.message.hasPrefix("Dan is a chore, which holds no shapes") } else { false } }(), "\(inside)")

        // A kind with its title is kept under both, and nested heads are kept as the rest are.
        let nested = try takeUp(h).plan(#"chore:not(chore"Eve"):edge-from("Cat")"#, names: [#"chore"Eve""#: id(4), "Cat": id(1)], binding: nil).get()
        expectEqual(nested.reads.ids, [id(4), id(1)])
        expectEqual(nested.reads.titles, [])
    },
    test("what a plan names is checked with no shape to ask it of") {
        let h = try shelf()
        let reader = try takeUp(h)
        // The shapes a title names are what every name says, and the tile's is the main actor's to say.
        expectThrowsNeedsMain { _ = try refusedName(#""Alpha""#, in: reader) }
        reader.answerNow()
        expectEqual(try refusedName(#""Alpha""#, in: reader), nil)
        expectEqual(try refusedName(#""Tiled""#, in: reader), nil, "the tile's name")
        expectEqual(try refusedName(#""Nobody""#, in: reader), .unknownTitle)
        expectEqual(try refusedName(#"chore:inside(:scope):not("Nobody")"#, scope: true, in: reader), .unknownTitle, "with a shape still to come")
        expectEqual(try refusedName("chore:inside(:scope)", scope: true, in: reader), nil, "the shape to come is not asked for")
        expectEqual(try refusedName("#\(uuid(99))", in: reader), .unknownID)
        expectEqual(try refusedName(#"chore:inside("Alpha")"#, in: reader), .cannotContain, "a chore holds nothing")
        expectEqual(try refusedName(#"chore:inside("Pantry")"#, in: reader), nil)
        expectEqual(try refusedName("chore", in: reader), nil, "a text that names no shape")
    },
    test("the shapes each title names are said in file order, every name read once") {
        let h = try shelf()
        h.editor.transact("Add") { transaction in
            transaction.insert(chore(id(40), caption: "Alpha"))
            transaction.update(inFile: id(11)) { $0[Caption.self] = "  Alpha\n" }
        }
        let reader = try takeUp(h)
        expectThrowsNeedsMain { _ = try reader.shapes(named: ["Alpha"]) }
        reader.answerNow()
        expectEqual(try reader.shapes(named: ["Alpha", "Tiled", "Nobody", "Pantry"]),
                    ["Alpha": [id(1), id(11), id(40)], "Tiled": [id(22)], "Pantry": [id(2)]], "titles as they are matched, and one nobody has left out")
        expectEqual(try reader.shapes(named: []), [:])
        #if DEBUG
        expectEqual(reader.universeWalks, 1)
        expectEqual(reader.derivedNamesAsked, 1)
        #endif
    },
    test("the facts the words of a reader take are noted, those of a word prepared later too, and say when one has moved") {
        let titled = Contributor(id: "kin-words") { registrar in
            registrar.queryPseudoClass("kin-titled", "it is kin, and so called", example: #":kin-titled("Ann")"#, argument: "name", reads: .file,
                                       prepare: { (file: QueryFilePreparation, text: String) -> KinFact in file.fact(KinFact.self) },
                                       matches: { shape, fact in fact.parents[shape.record.id] == nil ? .no : .yes })
        }
        // Without the words of kin that take no text, whose facts are taken as the file is.
        let plugins = queryPlugins(more: [Contributor(id: "kin-alone") { $0.service { _ in Kin() } }, titled])
        let h = try EditorHarness(plugins: plugins, file: CanvasFile(root: CanvasDocument(shapes: [chore(id(1), caption: "Alpha")])))
        let kin = try require(h.editor.service(Kin.self))
        let facts = QueryFactsRead()
        let reader = try require(h.editor.queries).reader(noting: facts)
        kin.parents = [id(1): [id(2)]]
        expect(!facts.moved(in: h.editor), "no word has taken it yet")
        let found = try terms(#":kin-titled("Ann")"#, in: reader)
        expectEqual(found.ids, [id(1)], "prepared when the reader first met it")
        expect(!facts.moved(in: h.editor), "as it was when it was taken")
        kin.parents = [:]
        expect(facts.moved(in: h.editor), "and it has moved since")

        // One whose facts are taken as the reader is made.
        let whole = try chained()
        let taken = QueryFactsRead()
        _ = try require(whole.editor.queries).reader(noting: taken)
        expect(taken.moved(in: whole.editor), "a fact that can't say how far it has come has moved, always")
    },
    test("a rechecked shape is answered alone; a shape that leaves an anchor not as it was says to ask whole") {
        let h = try yard()
        let first = try takeUp(h)
        let text = "chore[estimate>=5]:inside(corral[caption^=P])"
        let before = try terms(text, in: first)
        expectEqual(before.ids, [])
        estimate(6, 9, on: h)
        let second = try takeUp(h)
        let plan = try planned(text, scope: false, in: second)
        expectEqual(try second.recheck([id(6)], of: plan, scope: nil, since: before), [id(6)], "chore 6 matches now")
        expectEqual(try second.recheck([id(6), id(8)], of: plan, scope: nil, since: before), [id(6)], "and chore 8 does not")
        h.editor.transact("Rename") { $0.update(id(5)) { $0[Caption.self] = "Zen" } }
        let third = try takeUp(h)
        expectEqual(try third.recheck([id(5)], of: plan, scope: nil, since: before), nil, "the corral is an anchor, and no longer matches")
        expectEqual(try third.recheck([id(5), id(6)], of: plan, scope: nil, since: before), nil, "the anchor is no longer what it was among the shapes asked")
        expectEqual(try terms(text, in: third).ids, [], "and whole, it is the answer")
    },
    test("a shape that has gone matches nothing as it is rechecked, and leaves the anchors it was among not as they were") {
        let h = try chained()
        let first = try takeUp(h)
        let others = "*:not(pocket)", ends = "chore:edge-to(*)"
        let before = try terms(others, in: first), led = try terms(ends, in: first)
        expect(before.ids.contains(id(2)))
        expect(led.ids.contains(id(1)), "the first link leads from chore 1 to chore 2")
        h.editor.transact("Delete") { $0.delete([id(2)]) }
        let second = try takeUp(h)
        expectEqual(try second.recheck([id(2)], of: try planned(others, scope: false, in: second), scope: nil, since: before), [], "it is not there")
        expectEqual(try second.recheck([id(2)], of: try planned(ends, scope: false, in: second), scope: nil, since: led), nil, "every shape is not what it was")
    },
    test("a rechecked shape at an end of an edge a word of the plan may judge its carrier by says to ask whole") {
        let h = try chained()
        let before = try terms("link:uneven", in: try takeUp(h)), plain = try terms("chore:big", in: try takeUp(h))
        expectEqual(before.ids, [])
        estimate(2, 9, on: h)
        let reader = try takeUp(h)
        let uneven = try planned("link:uneven", scope: false, in: reader), big = try planned("chore:big", scope: false, in: reader)
        expectEqual(try reader.recheck([id(2)], of: uneven, scope: nil, since: before), nil, "links 11 and 12 match now, and neither was written")
        expectEqual(try terms("link:uneven", in: reader).ids, [id(11), id(12)])
        expectEqual(try reader.recheck([id(2)], of: big, scope: nil, since: plain), [id(2)], "a word beside a kind judges that kind alone, and no chore carries an edge")
        expectEqual(try reader.recheck([id(6)], of: uneven, scope: nil, since: before), [], "Fay has no edge")
    },
    test("a reader is handed to another thread whole, and answers there; what it says is the file as it was taken up") {
        let world = try ordered(customers: 3, orders: 9)
        let taken = try takeUp(world.h)
        let text = #":start-of(link:kin-of("Placed by"):ends-at(:scope))"#
        let customers = world.customers, harness = world.h
        let answers = try awaitResult {
            let away = try takeUp(harness)
            return await askedOffMain(away, text, of: customers)
        }
        expectEqual(answers.map(\.ids), (0..<3).map { index in stride(from: index, to: 9, by: 3).map { world.orders[$0] } })
        world.h.editor.transact("Add") { $0.insert(chore(id(500), caption: "Late")) }
        expectEqual(try terms("chore", in: taken).ids.count, 13, "it is the file as it was: no Late")
        expectEqual(try terms("chore", in: try takeUp(world.h)).ids.count, 14)
    },
])

/// What `text` matches for each of `scopes`, planned and asked on whichever thread this runs on, which is not the main actor's.
@concurrent
func askedOffMain(_ reader: sending QueryReader, _ text: String, of scopes: [ShapeID]) async -> [QueryTerms] {
    var answers: [QueryTerms] = []
    guard case .success(let plan) = reader.plan(text, binding: .scope) else { return [] }
    for scope in scopes {
        guard let found = try? reader.terms(of: plan, scope: scope) else { continue }
        answers.append(found)
    }
    return answers
}

/// The names of `shapes`, asked of a reader off the main actor: how many times it stopped for the main actor, what it asked there.
@concurrent
func namedOffMain(_ reader: sending QueryReader, _ shapes: [ShapeID]) async -> (names: [String?], stops: Int, asked: Int) {
    var stops = 0
    while true {
        do throws(QueryReaderStop) {
            let names = try reader.names(of: shapes)
            #if DEBUG
            let asked = reader.derivedNamesAsked
            #else
            let asked = 0
            #endif
            return (names, stops, asked)
        } catch {
            guard case .needsMain = error, stops < 3 else { return ([], stops, 0) }
            stops += 1
            try? await reader.answer()
        }
    }
}

/// A call that asks for the main actor says so.
@MainActor func expectThrowsNeedsMain(file: StaticString = #fileID, line: UInt = #line, _ body: () throws -> Void) {
    do {
        try body()
        expect(false, "asked for the main actor", file: file, line: line)
    } catch {
        guard case QueryReaderStop.needsMain = error else { return expect(false, "\(error)", file: file, line: line) }
    }
}
