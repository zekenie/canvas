import Canvas
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit

// An evaluation that waits for nothing: what only the main actor can say (a derived name, a word's
// verdict, a word's problems) stops it, the main actor is asked for all of what the step needs, and it
// runs again over what it kept. Each answer is the one a run that never stops gives; what was told
// is asked once; what a batch or a reach finished is not done again; a counter counts a run once.

/// A flagged chore is the one `:audited` says yes to and `:ailing` says needs an estimate.
private func flagged(_ record: AnyShapeRecord) -> AnyShapeRecord {
    var record = record
    record[Flagged.self] = true
    return record
}

/// `:ailing`, every chore, which says what's the matter with a flagged one.
private func ailingPlugin() -> Contributor {
    let estimate = ShapeProblem(field: "estimate", path: "/estimate", class: "needed", message: "estimate is needed")
    return Contributor(id: "ailing") { registrar in
        registrar.queryPseudoClass("ailing", "a chore that says what it needs", example: "chore:ailing", prepare: { _ in () },
                                   matches: { shape, _ in shape.record.kind == Chore.kind ? .yes : .no },
                                   problems: { record, _, _, _ in record[Flagged.self] == true ? [estimate] : [] })
    }
}

/// `:cancelling`, which cancels the running task as the main actor is first asked of it, and says yes.
private func cancellingPlugin(_ running: Running, _ asked: Box<Int>) -> Contributor {
    Contributor(id: "cancelling") { registrar in
        registrar.queryPseudoClass("cancelling", "it cancels the query asking", example: ":cancelling", prepare: { _ in () },
                                   matches: { shape, _ in shape.record.kind == Chore.kind ? .onMain : .no },
                                   onMain: { _, _, _, _ in
                                       asked.value += 1
                                       running.task?.cancel()
                                       return true
                                   })
    }
}

/// Tiles 1 to 4 ("Tile 1" to "Tile 4", names derived on the main actor), chores 11 to 16 ("Alpha" to "Zeta"), of which 11 and 15
/// are flagged; corral 21 "Pen" holds chores 11 and 12, corral 22 "Bin" chores 13 and 14, and chores 15 and 16 are in none; a wire 31
/// runs from chore 11 to chore 12. In file order: 1, 2, 3, 4, 21, 11, 12, 22, 13, 14, 15, 16, 31.
@MainActor private func stopped(calls: MainCalls = MainCalls(), heavy: Tally = Tally(), more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let tiles = (1...4).map { tile(id($0), label: "Tile \($0)") }
    let shapes = tiles + [
        corral(id(21), caption: "Pen"), held(flagged(chore(id(11), caption: "Alpha")), in: id(21)), held(chore(id(12), caption: "Beta"), in: id(21)),
        corral(id(22), caption: "Bin"), held(chore(id(13), caption: "Gamma"), in: id(22)), held(chore(id(14), caption: "Delta"), in: id(22)),
        flagged(chore(id(15), caption: "Epsilon")), chore(id(16), caption: "Zeta"), link(id(31), id(11), id(12)),
    ]
    let plugins = queryPlugins(words: false, more: [CorralsPlugin(), corralCaptionsPlugin(), wordsPlugin(calls: calls, heavy: heavy), shoutsPlugin(),
                                                    ailingPlugin()] + more)
    return try EditorHarness(plugins: plugins, file: CanvasFile(root: CanvasDocument(shapes: shapes)))
}

#if DEBUG
/// What the main actor was asked of one query.
private struct Asked: Equatable {
    var names = 0
    var verdicts = 0
    var problems = 0
    var slices = 0
}

/// The counters of `queries` since `before`.
@MainActor private func asked(by queries: QueryState, since before: Asked) -> Asked {
    Asked(names: queries.derivedTitlesAsked - before.names, verdicts: queries.verdictsAsked - before.verdicts,
          problems: queries.problemsAsked - before.problems, slices: queries.mainSlices - before.slices)
}

@MainActor private func counted(_ queries: QueryState) -> Asked {
    Asked(names: queries.derivedTitlesAsked, verdicts: queries.verdictsAsked, problems: queries.problemsAsked, slices: queries.mainSlices)
}
#endif

@MainActor let stopTests = Suite("An evaluation that stops for the main actor", [
    test("derived names asked in several branches: each branch stops for its own, and the answer is the one a run that never stops gives") {
        let h = try stopped()
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        let text = #":is(#\#(uuid(1))[caption="Tile 1"], #\#(uuid(2))[caption="Tile 2"], #\#(uuid(3))[caption="Tile 9"])"#
        expectEqual(try matched(text, on: h), [1, 2].map(id))
        expectEqual(asked(by: queries, since: before), Asked(names: 4, verdicts: 0, problems: 0, slices: 4),
                    "each branch asks the tile it holds, and the warning for the name no tile has asks the one left")
        // Every name at once, then the rest of the query over what was told: no tile is asked twice.
        let all = counted(queries)
        expectEqual(try matched(#""Tile 2", tile[caption="Tile 4"], tile:contains("Tile")"#, on: h), [1, 2, 3, 4].map(id))
        expectEqual(asked(by: queries, since: all), Asked(names: 4, verdicts: 0, problems: 0, slices: 1),
                    "four tiles, asked of the main actor in one stop however many branches name them")
    },
    test("a verdict under :has and one under :not: each asked once, and the answers are the plain ones") {
        let calls = MainCalls()
        let h = try stopped(calls: calls)
        let queries = try require(h.editor.queries)
        expectMatches(["corral:has(chore:audited)": [21], "corral:has(> chore:audited)": [21], "chore:not(:audited)": [12, 13, 14, 16],
                       "corral:not(:has(chore:audited))": [22]], on: h)
        let before = counted(queries)
        calls.onMain = 0
        // The same word in two branches: its verdicts are told once.
        expectEqual(try matched("chore:audited, chore:not(:audited)", on: h), [11, 12, 13, 14, 15, 16].map(id))
        expectEqual(calls.onMain, 6, "six chores, each asked once")
        expectEqual(asked(by: queries, since: before).verdicts, 6)
    },
    test("problems listed on rows: names, verdicts and problems stop the answer in turn, and the rows are the plain ones") {
        let h = try stopped()
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        let result = try answer(#"tile[caption="Tile 2"], chore:ailing:audited"#, on: h)
        expectEqual(result.rows.map(\.id), [2, 11, 15].map(id))
        expectEqual(result.rows.map(\.title), ["Tile 2", "Alpha", "Epsilon"])
        expectEqual(result.rows.map { $0.problems?.map(\.field) }, [nil, ["estimate"], ["estimate"]])
        let used = asked(by: queries, since: before)
        expectEqual(used.problems, 3, "each row asked once")
        expectEqual(used.names, 4, "the four tiles at once")
        expectEqual(used.slices, 3, "names, verdicts, problems: a slice each")
    },
    test("a run wholly on the main actor asks at once and gives the answer the run that awaits gives") {
        let h = try stopped()
        let queries = try require(h.editor.queries)
        for text in [#"tile[caption="Tile 2"], chore:ailing:audited"#, "chore:audited, chore:not(:audited)", "corral:has(chore:audited)", #""Tile 3", chore:ailing"#] {
            let awaited = try answer(text, on: h)
            let now = try queries.runAtOnce(QueryRequest(text))
            expectEqual(now.rows, awaited.rows, text)
            expectEqual(now.count, awaited.count, text)
            expectEqual(now.warnings, awaited.warnings, text)
        }
        expectEqual(queries.liveSnapshots, 0)
    },
    test("a run wholly on the main actor lets nothing run between its slices") {
        let slow = SlowWord()
        slow.cost = { _ in .microseconds(300) }
        let markedAt = Box<Int?>(nil)
        slow.onAsk = { _ in
            guard slow.calls == 1 else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { markedAt.value = slow.calls } }
        }
        let h = try EditorHarness(plugins: queryPlugins(more: [slowPlugin(slow)]), file: manyChores(100))
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        let result = try queries.runAtOnce(QueryRequest("chore:slow", countOnly: true))
        expectEqual(result.count, 100)
        expectEqual(slow.calls, 100)
        expect(asked(by: queries, since: before).slices > 5, "the verdicts took several slices")
        expectEqual(markedAt.value, nil, "what was queued behind the first slice waited for them all")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        expectEqual(markedAt.value, 100, "and ran after")
    },
    test("a batch whose fifth request stops goes on from it: the answers before it are kept, and nothing before it is worked out again") {
        let heavy = Tally()
        let h = try stopped(heavy: heavy)
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        // Bound to a shape each, so none shares what another matched.
        let bound = { (number: Int) in QueryMatchRequest("chore:heavy:not(:scope)", scope: id(number)) }
        var requests = (11...14).map(bound)
        requests.append(QueryMatchRequest("chore:audited"))
        requests += (15...16).map(bound)
        requests.append(QueryMatchRequest("tile"))
        let answers = try batched(requests, on: h)
        expectEqual(answers.compactMap { found($0)?.count }, [0, 0, 0, 0, 2, 0, 0, 4], "no chore here has an estimate of 5")
        expectEqual(found(answers[4])?.ids, [11, 15].map(id))
        expectEqual(heavy.count, 6 * 5, "each of the six requests that ask it asked the five chores but its own once: none again after the fifth stopped")
        expectEqual(asked(by: queries, since: before), Asked(names: 0, verdicts: 6, problems: 0, slices: 1))
    },
    test("a cancellation between two stops ends the query before it asks again") {
        let running = Running()
        let verdicts = Box(0)
        let h = try stopped(more: [cancellingPlugin(running, verdicts)])
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        let task = Task { @MainActor in try await queries.run(QueryRequest(#":is(chore:cancelling, tile[caption="Tile 1"])"#)) }
        running.task = task
        expectEqual(try thrown(by: task)?.reason, .cancelled)
        expect(verdicts.value >= 1, "the first stop was asked")
        expectEqual(asked(by: queries, since: before).names, 0, "the second was never asked")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        expectEqual(asked(by: queries, since: before).names, 0, "nor after")
        expectEqual(queries.liveSnapshots, 0)
        expectEqual(try matched("#\(uuid(1))", on: h), [id(1)], "the next query runs")
    },
    test("5,000 derived names stop a query once for each step that reads them, not once a shape: what it asks of a shape is asked again for a stop, never more") {
        let heavy = Tally()
        let tiles = (1...5_000).map { tile(id($0), label: "Tile \($0)") }
        let h = try EditorHarness(plugins: queryPlugins(words: false, more: [wordsPlugin(heavy: heavy), shoutsPlugin()]),
                                  file: CanvasFile(root: CanvasDocument(shapes: tiles + [chore(id(5_001), caption: "Alpha"), link(id(5_002), id(1), id(2))])))
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        // The names are read of the tiles the word leaves: one stop, so each is judged twice at most.
        expectEqual(try matched(#"tile:not(:heavy)[caption^="Tile 499"]"#, on: h).count, 11)
        expectEqual(asked(by: queries, since: before).names, 5_000, "each name once")
        expect(heavy.count <= 2 * 5_000, "the word was asked \(heavy.count) times of 5,000 tiles")
        // Many branches that each stop for a tile of its own: each stop runs the branches before it again, over the few shapes each has.
        let one = heavy.count, again = counted(queries)
        let branches = (1...40).map { #"#\#(uuid($0)):not(:heavy)[caption="Tile \#($0)"]"# }.joined(separator: ", ")
        expectEqual(try matched(branches, on: h).count, 40)
        expectEqual(asked(by: queries, since: again).names, 40)
        expectEqual(heavy.count - one, 80, "a branch of the list is kept once it is done")
        // A batch, each request stopping for names of its own: none is worked out again for another's.
        let two = heavy.count, third = counted(queries)
        let answers = try batched((1...200).map { QueryMatchRequest(#"tile:is(:scope):not(:heavy)[caption^="Tile"]"#, scope: id($0)) }, on: h)
        expectEqual(answers.compactMap { found($0)?.ids }, (1...200).map { [id($0)] })
        expectEqual(asked(by: queries, since: third).names, 200)
        expect(heavy.count - two <= 2 * 5_000, "asked \(heavy.count - two) times for 200 requests")
    },
    test("a request refused after a stop is that request's answer alone, and the rest go on") {
        let h = try stopped()
        let queries = try require(h.editor.queries)
        let before = counted(queries)
        let answers = try batched([QueryMatchRequest("chore:audited"), QueryMatchRequest(#"chore:edge-to("Nope")"#), QueryMatchRequest(#"tile"Tile 2""#)], on: h)
        expectEqual(answers.compactMap { found($0)?.ids }, [[id(11), id(15)], [id(2)]])
        expectEqual(refused(answers[1])?.reason, .unknownTitle, "known once every name is read, which the main actor was asked for")
        expectEqual(asked(by: queries, since: before), Asked(names: 4, verdicts: 6, problems: 0, slices: 2))
        expectEqual(queries.liveSnapshots, 0)
    },
    test("a word that asks queries of its own while the main actor answers a run gets its answers, and the run its own") {
        let inner = Box<[[ShapeID]]>([])
        let nosy = Contributor(id: "nosy") { registrar in
            registrar.queryPseudoClass("nosy", "a chore, which asks what is called Tile 2 to say so", example: ":nosy", prepare: { _ in () },
                                       matches: { shape, _ in shape.record.kind == Chore.kind ? .onMain : .no },
                                       onMain: { _, _, _, context in
                                           guard let queries = context.editor.queries, let reader = try? queries.reader(),
                                                 let plan = try? reader.plan(#""Tile 2""#, binding: nil).get() else { return false }
                                           _ = try? reader.terms(of: plan, scope: nil)
                                           reader.answerNow()
                                           let read = (try? reader.terms(of: plan, scope: nil))?.ids ?? []
                                           let ran = (try? queries.runAtOnce(QueryRequest(#"tile[caption="Tile 3"]"#)))?.rows.map(\.id) ?? []
                                           inner.value.append(read + ran)
                                           return read == [id(2)]
                                       })
        }
        let h = try stopped(more: [nosy])
        let queries = try require(h.editor.queries)
        let text = #"chore:nosy, tile[caption="Tile 1"]"#
        expectEqual(try queries.runAtOnce(QueryRequest(text)).rows.map(\.id), [1, 11, 12, 13, 14, 15, 16].map(id))
        expectEqual(inner.value, Array(repeating: [id(2), id(3)], count: 6))
        expectEqual(try matched(text, on: h).count, 7, "and one that awaits the main actor")
        expectEqual(queries.liveSnapshots, 0)
    },
    test("what a run again does is counted once: the walk of every shape, a compound's start, a reach's steps") {
        let h = try stopped()
        let queries = try require(h.editor.queries)
        let walks = queries.universeWalks, seeds = queries.seededFromAnchors
        expectEqual(try matched(#"chore:wired-to("Beta"):audited, tile[caption="Tile 1"]"#, on: h), [1, 11].map(id))
        expectEqual(queries.universeWalks - walks, 1)
        expectEqual(queries.seededFromAnchors - seeds, 1, "the compound that started from its anchors, once, though it stopped for verdicts")
    },
    test("a reach whose steps stop goes on from the step that stopped: each step is counted and asked once") {
        // 12 -> 11, 13 -> 12, 14 -> 13 (wires), and :wired-to(:scope) steps upstream.
        let wires = [link(id(31), id(12), id(11)), link(id(32), id(13), id(12)), link(id(33), id(14), id(13))]
        let tiles: [AnyShapeRecord] = []
        let chores = [flagged(chore(id(11), caption: "Alpha")), flagged(chore(id(12), caption: "Beta")), chore(id(13), caption: "Gamma"),
                      flagged(chore(id(14), caption: "Delta"))]
        let h = try EditorHarness(plugins: queryPlugins(words: false, more: [wordsPlugin(), shoutsPlugin()]),
                                  file: CanvasFile(root: CanvasDocument(shapes: tiles + chores + wires)))
        let queries = try require(h.editor.queries)
        let steps = queries.reachSteps, verdicts = queries.verdictsAsked
        let reach = try reached(from: 11, step: "chore:wired-to(:scope):audited", between: "link:ends-at(:scope)", on: h)
        expectEqual(reach.ids, [12].map(id), "12 is flagged and wired to 11; 13 is not flagged, so the walk ends")
        expectEqual(reach.hops, [1])
        expectEqual(queries.reachSteps - steps, 2, "11 and 12 were stepped from, each once")
        expectEqual(queries.verdictsAsked - verdicts, 2, "the chores each step found, asked once")
    },
])
