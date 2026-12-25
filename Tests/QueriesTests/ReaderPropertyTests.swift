import Canvas
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// What a reader's answer went by, held to what `QueryTerms` promises: random files (places in places, several boards, links of
// several types, stand-ins, names named and derived, words with facts and without), random queries asked of random shapes, one
// random edit, and the same asked again. Whenever an answer differs, the edit is one the first answer was told of: a shape it
// met was written, added, removed or moved; a shape was put in or taken from a container it met (or one of the containers of
// one it met); an edge of a type the plan reads changed, with an end (as it reads, or as it was drawn, for a query that asks that: `:as-drawn`)
// whose edges it read; a fact its words read moved; a name it looks
// shapes up by came or went; a shape it names by id came or went. Else the test fails, with the seed, the query and the edit.

// MARK: What the words read

/// Who was given something: a fact, with how often it has changed.
@MainActor final class Gifts {
    var given: Set<ShapeID> = [] {
        didSet { revision += 1 }
    }
    private(set) var revision = 0
}

extension Gifts: EditorService {}

struct GiftsFact: QueryFileFact {
    let given: Set<ShapeID>

    static func current(in editor: CanvasEditor) -> GiftsFact { GiftsFact(given: editor.service(Gifts.self)?.given ?? []) }
    static func revision(in editor: CanvasEditor) -> Int? { editor.service(Gifts.self)?.revision }
}

/// What `:starts("A")` judges by: the text, and who was given something.
struct StartsFact: Sendable {
    let text: String
    let given: Set<ShapeID>
}

/// The chores of estimate 5 or more: a fact each chore's own record shows, so its revision never moves (`QueryFileFact.revision(in:)`).
struct HeftyFact: QueryFileFact {
    let hefty: Set<ShapeID>

    static func current(in editor: CanvasEditor) -> HeftyFact {
        var hefty: Set<ShapeID> = []
        editor.topology?.snapshot().forEachShape(inFileOrder: { record, _ in if (record.props as? Chore)?.estimate ?? 0 >= 5 { hefty.insert(record.id) } })
        return HeftyFact(hefty: hefty)
    }

    static func revision(in editor: CanvasEditor) -> Int? { 0 }
}

/// `:gifted` (a shape the fact says was given something, seeded by it), `:big` (a chore of estimate 5 or more, by its record
/// alone), `:busy` (a shape with two edges or more, by its edges), `:starts("A")` (a caption that starts so, or a shape that was
/// given something: a word that takes a text, prepared when a plan that has it is asked), `:hefty` (what `:big` says, seeded by a fact
/// each chore's own record shows) and `:uneven` (a link between two chores of different estimates, by the records at its ends).
func readerWordsPlugin() -> Contributor {
    Contributor(id: "reader-words") { registrar in
        registrar.service { _ in Gifts() }
        registrar.queryPseudoClass("gifted", "it was given something", example: ":gifted", reads: .file,
                                   prepare: { (file: QueryFilePreparation) in file.fact(GiftsFact.self).given },
                                   seeds: { $0 },
                                   matches: { shape, given in given.contains(shape.record.id) ? .yes : .no })
        registrar.queryPseudoClass("big", "a chore of estimate 5 or more", example: "chore:big", reads: .file,
                                   prepare: { (_: QueryFilePreparation) in () },
                                   matches: { shape, _ in ((shape.record.props as? Chore)?.estimate ?? 0) >= 5 ? .yes : .no })
        registrar.queryPseudoClass("starts", "its caption starts with a text, or it was given something", example: #":starts("A")"#, argument: "text",
                                   reads: .file,
                                   prepare: { (file: QueryFilePreparation, text: String) in StartsFact(text: text, given: file.fact(GiftsFact.self).given) },
                                   matches: { shape, fact in
                                       (shape.record[Caption.self]?.hasPrefix(fact.text) == true || fact.given.contains(shape.record.id)) ? .yes : .no
                                   })
        registrar.queryPseudoClass("busy", "it has two edges or more", example: ":busy", reads: .file,
                                   prepare: { (_: QueryFilePreparation) in () },
                                   matches: { shape, _ in shape.topology.edges(of: shape.record.id).count >= 2 ? .yes : .no })
        registrar.queryPseudoClass("hefty", "a chore of estimate 5 or more", example: "chore:hefty", reads: .file,
                                   prepare: { (file: QueryFilePreparation) in file.fact(HeftyFact.self).hefty },
                                   seeds: { $0 },
                                   matches: { shape, hefty in hefty.contains(shape.record.id) ? .yes : .no })
        registrar.queryPseudoClass("uneven", "a link between two chores of different estimates", example: "link:uneven", reads: .file,
                                   prepare: { (_: QueryFilePreparation) in () },
                                   matches: { shape, _ in
                                       func estimate(_ id: ShapeID) -> Int? { (shape.topology.shape(id)?.props as? Chore)?.estimate }
                                       return shape.topology.edges(carriedBy: shape.record.id).contains { estimate($0.source) != estimate($0.target) } ? .yes : .no
                                   })
    }
}

/// What tiles whose label is "?" are called, which no record shows.
@MainActor final class Nicknames {
    var given: [ShapeID: String] = [:]
}

/// The fixtures' names, but a tile labelled "?" goes by its nickname: a derived name that moves with no record written.
@MainActor private func nicknamesPlugin(_ nicknames: Nicknames) -> Contributor {
    Contributor(id: "names") { registrar in
        registrar.queryNames(attribute: Caption.key.rawValue,
                             source: { kind, registry in
                                 kind == Tile.kind ? .derived : registry.properties(for: kind).contains(Caption.key) ? .named : .none
                             },
                             named: { folded($0[Caption.self]) },
                             derived: { record, _ in
                                 let label = (record.props as? Tile)?.label
                                 return folded(label == "?" ? nicknames.given[record.id] : label)
                             },
                             fold: { folded($0) })
    }
}

/// What both worlds install: the fixtures, corrals, stand-ins that turn a flagged chore away, kin and the words above.
@MainActor private func worldPlugins(_ nicknames: Nicknames) -> [any CanvasPlugin] {
    queryPlugins(names: false, more: [nicknamesPlugin(nicknames), boardNamesPlugin(), CorralsPlugin(), corralCaptionsPlugin(), StandInsPlugin(turnsFlaggedAway: true),
                                      kinPlugin(), readerWordsPlugin()])
}

// MARK: The world

private let names = ["Ann", "Bea", "Cat", "Dan", "Eve", "Fay"]

/// The number an id was made from.
private func short(_ id: ShapeID) -> Int { Int(id.description.suffix(12)) ?? 0 }

/// A file that edits are made to, and the dice that make them.
@MainActor private final class World {
    let h: EditorHarness
    var dice: Dice
    var next = 0
    let kin: Kin, gifts: Gifts, nicknames = Nicknames()
    /// How many answers the lenses were given.
    var answers = 0

    struct Item {
        let id: ShapeID
        let kind: String
        let board: BoardID
        let container: ShapeID?
    }

    init(seed: UInt64) throws {
        var dice = Dice(state: seed)
        var boards: [ShapeID?: [AnyShapeRecord]] = [nil: []]
        var owners: [ShapeID?] = [nil]
        var chores: [ShapeID] = [], every: [ShapeID] = []
        var made = 0
        func fresh() -> ShapeID {
            made += 1
            every.append(id(made))
            return id(made)
        }
        func caption(_ dice: inout Dice) -> String? { dice.chance(80) ? names[dice.below(names.count)] : nil }
        func fill(_ owner: ShapeID?, depth: Int, _ dice: inout Dice) {
            var corrals: [ShapeID] = []
            for _ in 0..<(depth == 0 ? 7 : 4 + dice.below(3)) {
                let n = fresh()
                let holder = !corrals.isEmpty && dice.chance(50) ? corrals[dice.below(corrals.count)] : nil
                var record: AnyShapeRecord
                switch dice.below(12) {
                case 0, 1:
                    record = corral(n, caption: caption(&dice))
                    corrals.append(n)
                case 2 where depth < 2, 3 where depth < 2:
                    record = pocket(n, caption: caption(&dice))
                case 4:
                    record = tile(n, label: dice.chance(70) ? names[dice.below(names.count)] : "?")
                default:
                    record = chore(n, caption: caption(&dice), Chore(unit, estimate: dice.chance(60) ? dice.below(10) : nil))
                    chores.append(n)
                }
                if let holder { record = held(record, in: holder) }
                boards[owner, default: []].append(record)
                if record.kind == Pocket.kind {
                    boards[n] = []
                    owners.append(n)
                    fill(n, depth: depth + 1, &dice)
                }
            }
        }
        fill(nil, depth: 0, &dice)
        if chores.isEmpty {
            let n = fresh()
            chores.append(n)
            boards[nil, default: []].append(chore(n, caption: "Ann"))
        }
        for _ in 0..<2 { boards[nil, default: []].append(proxy(fresh(), [chores[dice.below(chores.count)]])) }
        boards[nil, default: []].append(lens(fresh(), asks: "q"))
        let ends = every
        for _ in 0..<(every.count / 2) {
            func end() -> ShapeID? { dice.chance(8) ? nil : ends[dice.below(ends.count)] }
            var record = AnyShapeRecord(ShapeRecord(id: fresh(), Link(from: end(), to: end())))
            record[Grade.self] = [nil, .hot, .loose][dice.below(3)]
            boards[owners[dice.below(owners.count)], default: []].append(record)
        }
        let children = Dictionary(uniqueKeysWithValues: boards.compactMap { owner, shapes in owner.map { ($0, CanvasDocument(shapes: shapes)) } })
        let file = CanvasFile(root: CanvasDocument(shapes: boards[nil] ?? []), children: children)
        h = try EditorHarness(plugins: worldPlugins(nicknames), file: file)
        next = made
        kin = try require(h.editor.service(Kin.self))
        gifts = try require(h.editor.service(Gifts.self))
        var kind: [ShapeID: [ShapeID]] = [:]
        for _ in 0..<5 { kind[ends[dice.below(ends.count)]] = [ends[dice.below(ends.count)]] }
        kin.parents = kind
        gifts.given = Set((0..<4).map { _ in ends[dice.below(ends.count)] })
        self.dice = dice
    }

    func inventory() -> [Item] {
        var items: [Item] = []
        h.editor.topology?.snapshot().forEachShape(inFileOrder: { record, board in
            items.append(Item(id: record.id, kind: record.kind.rawValue, board: board, container: record.container))
        })
        return items
    }

    func fresh() -> ShapeID {
        next += 1
        return id(next)
    }

    /// Runs `body` on the board, which may be the one the editor shows.
    func commit(on board: BoardID, _ name: String, _ body: @escaping (inout Transaction) -> Void) {
        h.editor.transact(on: board, name) { body(&$0) }
    }

    /// One random edit, biased to the shapes in `focus` where it can be; what it did, for a failure to say.
    func edit(focusing focus: [ShapeID]) -> String {
        let items = inventory()
        if items.count < 20 { return add(on: .root, items: items) }
        func pick(_ kinds: Set<String>? = nil) -> Item? {
            let eligible = items.filter { kinds?.contains($0.kind) ?? true }
            guard !eligible.isEmpty else { return nil }
            if dice.chance(85) {
                let near = eligible.filter { focus.contains($0.id) }
                if !near.isEmpty { return near[dice.below(near.count)] }
            }
            return eligible[dice.below(eligible.count)]
        }
        func anyShape() -> ShapeID? { pick()?.id }
        func boardsAvailable() -> [BoardID] { [.root] + items.filter { $0.kind == "pocket" }.map { BoardID(owner: $0.id) } }
        switch dice.below(24) {
        case 0, 1:
            guard let target = pick(["chore"]) else { return "no chore to write" }
            let value = dice.chance(80) ? dice.below(10) : nil
            commit(on: target.board, "Estimate") { $0.update(target.id, as: Chore.self) { $0.props.estimate = value } }
            return "wrote chore \(short(target.id))'s estimate: \(value.map(String.init) ?? "none")"
        case 2, 3:
            guard let target = pick(["chore", "pocket", "corral", "tile"]) else { return "nothing to rename" }
            let name = dice.chance(85) ? names[dice.below(names.count)] : nil
            if target.kind == "tile", dice.chance(40) {
                nicknames.given[target.id] = name
                return "nicknamed tile \(short(target.id)): \(name ?? "none")"
            }
            if target.kind == "tile" {
                commit(on: target.board, "Relabel") { $0.update(target.id, as: Tile.self) { $0.props.label = name ?? "Plain" } }
                return "relabelled tile \(short(target.id)): \(name ?? "Plain")"
            }
            commit(on: target.board, "Rename") { $0.update(target.id) { $0[Caption.self] = name } }
            return "renamed \(target.kind) \(short(target.id)): \(name ?? "none")"
        case 4, 5, 6:
            let boards = boardsAvailable()
            var board = boards[dice.below(boards.count)]
            if dice.chance(60), let near = pick(), boards.contains(near.board) { board = near.board }
            return add(on: board, items: items)
        case 7, 8:
            guard let target = pick() else { return "nothing to delete" }
            commit(on: target.board, "Delete") { $0.delete([target.id]) }
            return "deleted \(target.kind) \(short(target.id))"
        case 9, 10:
            guard let target = pick(["link"]) else { return "no link to retarget" }
            let from = dice.chance(50) ? anyShape() : nil, to = dice.chance(60) ? anyShape() : nil
            if from == nil, to == nil { return "left link \(short(target.id)) as it was" }
            commit(on: target.board, "Retarget") { transaction in
                transaction.update(target.id, as: Link.self) { link in
                    if let from { link.props.from = from }
                    if let to { link.props.to = to }
                }
            }
            return "retargeted link \(short(target.id)): from \(from.map { String(short($0)) } ?? "as it was"), to \(to.map { String(short($0)) } ?? "as it was")"
        case 11, 12:
            guard let target = pick() else { return "nothing to move" }
            return move(target, items: items, boards: boardsAvailable())
        case 13:
            guard let target = pick() else { return "nothing to restack" }
            let front = dice.chance(50)
            commit(on: target.board, "Restack") { front ? $0.bringToFront(target.id) : $0.sendToBack(target.id) }
            return "sent \(target.kind) \(short(target.id)) to the \(front ? "front" : "back")"
        case 14:
            guard let target = anyShape() else { return "no one to give a parent" }
            let parents = (0..<dice.below(3)).compactMap { _ in anyShape() }
            kin.parents[target] = parents.isEmpty ? nil : parents
            if dice.chance(50) { gifts.given.formSymmetricDifference([target]) }
            return "kin of \(short(target)): \(parents.map { String(short($0)) }); gifts toggled or not"
        case 15:
            guard let target = pick(["link"]) else { return "no link to grade" }
            let grade = [nil, LinkGrade.hot, .loose][dice.below(3)]
            commit(on: target.board, "Grade") { $0.update(target.id) { $0[Grade.self] = grade } }
            return "graded link \(short(target.id)): \(grade.map(\.rawValue) ?? "plain")"
        case 16, 17:
            guard let target = pick(["proxy"]) else { return "no proxy" }
            let cited = (0..<dice.below(4)).compactMap { _ in pick(["chore", "pocket", "tile"])?.id }
            commit(on: target.board, "Cite") { $0.update(target.id, as: Proxy.self) { $0.props.stands = cited.map { Citation($0) } } }
            return "proxy \(short(target.id)) stands for \(cited.map(short))"
        case 18, 19:
            guard let target = items.first(where: { $0.kind == "lens" }) else { return "no lens" }
            answers += 1
            let shapes = (0..<dice.below(4)).compactMap { _ in anyShape() }
            h.editor.topology?.provide([target.id: provided("q", shapes, answers)])
            return "lens \(short(target.id)) was told \(shapes.map(short))"
        case 20:
            guard let target = pick(["chore"]) else { return "no chore to flag" }
            commit(on: target.board, "Flag") { $0.update(target.id) { $0[Flagged.self] = $0[Flagged.self] == true ? nil : true } }
            return "flagged or unflagged chore \(short(target.id))"
        case 21:
            guard let target = pick(["link"]) else { return "no link to free" }
            commit(on: target.board, "Free") { $0.update(target.id, as: Link.self) { $0.props.to = nil } }
            return "freed the end of link \(short(target.id))"
        default:
            guard let target = pick(["chore", "corral"]) else { return "nothing to turn" }
            commit(on: target.board, "Turn") { transaction in
                if target.kind == "corral" { transaction.turn(target.id, into: Chore(unit)) } else { transaction.turn(target.id, into: Corral(unit)) }
            }
            return "turned \(target.kind) \(short(target.id)) into a \(target.kind == "corral" ? "chore" : "corral")"
        }
    }

    private func add(on board: BoardID, items: [Item]) -> String {
        let made = fresh()
        let corrals = items.filter { $0.kind == "corral" && $0.board == board }
        let container = !corrals.isEmpty && dice.chance(50) ? corrals[dice.below(corrals.count)].id : nil
        var record: AnyShapeRecord
        let kind: String
        switch dice.below(5) {
        case 0:
            record = tile(made, label: names[dice.below(names.count)])
            kind = "tile"
        case 1:
            let ends = items.map(\.id)
            record = link(made, ends.isEmpty ? made : ends[dice.below(ends.count)], ends.isEmpty ? made : ends[dice.below(ends.count)],
                          grade: [nil, .hot, .loose][dice.below(3)])
            kind = "link"
        case 2:
            record = corral(made, caption: names[dice.below(names.count)])
            kind = "corral"
        default:
            record = chore(made, caption: dice.chance(85) ? names[dice.below(names.count)] : nil, Chore(unit, estimate: dice.chance(60) ? dice.below(10) : nil))
            kind = "chore"
        }
        if let container { record = held(record, in: container) }
        let inserted = record
        commit(on: board, "Add") { $0.insert(inserted) }
        return "added \(kind) \(short(made)) on \(board.owner.map { "pocket \(short($0))'s board" } ?? "the top board")\(container.map { ", in corral \(short($0))" } ?? "")"
    }

    private func move(_ target: Item, items: [Item], boards: [BoardID]) -> String {
        if dice.chance(60) {
            let corrals = items.filter { $0.kind == "corral" && $0.board == target.board && $0.id != target.id }
            var holders: [ShapeID?] = corrals.map(\.id)
            holders.append(nil)
            let holder = holders[dice.below(holders.count)]
            // Never into itself or what it holds.
            if let holder, let topology = h.editor.topology?.snapshot(), topology.isInside(holder, target.id) { return "left \(target.kind) \(short(target.id)) where it was" }
            commit(on: target.board, "Move") { $0.setContainer(target.id, to: holder) }
            return "moved \(target.kind) \(short(target.id)) into \(holder.map { "corral \(short($0))" } ?? "no container")"
        }
        let others = boards.filter { $0 != target.board }
        guard !others.isEmpty else { return "left \(target.kind) \(short(target.id)) where it was" }
        let board = others[dice.below(others.count)]
        if let owner = board.owner, owner == target.id || (h.editor.topology?.snapshot().isInside(owner, target.id) ?? false) {
            return "left \(target.kind) \(short(target.id)) where it was"
        }
        var moved = false
        h.editor.transact("Move to another board") { moved = $0.move([target.id], from: target.board, to: board) }
        return "moved \(target.kind) \(short(target.id)) to \(board.owner.map { "pocket \(short($0))'s board" } ?? "the top board")\(moved ? "" : " (refused)")"
    }
}

// MARK: The queries

/// A query over the world's words, written with the dice: heads, attributes, the words with and without facts, titles, ids, the
/// transitive edge words, `:has`, `:dangling`, `:as-drawn`, and `:scope` where it is bound.
private func extraQuery(_ dice: inout Dice, scoped: Bool, ids: [ShapeID]) -> String {
    func anchor(depth: Int) -> String {
        switch dice.below(depth > 0 ? 6 : 4) {
        case 0 where scoped, 1 where scoped: return ":scope"
        case 2: return "\"\(names[dice.below(names.count)])\""
        case 3: return ids.isEmpty ? "chore" : "#\(ids[dice.below(ids.count)].description)"
        case 4 where dice.chance(50): return several(&dice, ids: ids)
        case 4: return query(depth: depth - 1)
        default: return "chore[caption^=\(["A", "B", "C", "D", "E", "F"][dice.below(6)])]"
        }
    }
    func place(depth: Int) -> String {
        switch dice.below(3) {
        case 0 where scoped: ":scope"
        case 1: "corral"
        default: ["pocket", "corral[caption]", "\"\(names[dice.below(names.count)])\""][dice.below(3)]
        }
    }
    func test(depth: Int) -> String {
        switch dice.below(28) {
        case 0: return "[caption=\"\(names[dice.below(names.count)])\"]"
        case 1: return "[caption^=\(["A", "B", "C", "D", "E", "F"][dice.below(6)])]"
        case 2: return "[estimate>=\(dice.below(10))]"
        case 3: return dice.chance(70) ? ":big" : ":starts(\"\(["A", "B", "C", "D", "E", "F"][dice.below(6)])\")"
        case 4: return ":gifted"
        case 5: return ":busy"
        case 6: return ":kin-of(\(anchor(depth: depth)))"
        case 7: return ":vaguely-kin-of(\(anchor(depth: depth)))"
        case 8: return ":inside(\(place(depth: depth)))"
        case 9: return ":has(\(query(depth: depth - 1)))"
        case 10: return ":not(\(query(depth: depth - 1)))"
        case 11: return ":edge-to(\(anchor(depth: depth)))"
        case 12: return ":edge-from(\(anchor(depth: depth)))"
        case 13: return ":downstream-of(\(anchor(depth: depth)))"
        case 14: return ":upstream-of(\(anchor(depth: depth)))"
        case 15: return ":component-of(\(anchor(depth: depth)))"
        case 16: return ":between(\(anchor(depth: depth)), \(anchor(depth: depth)))"
        case 17: return ":start-of(\(anchor(depth: depth)))"
        case 18: return ":end-of(\(anchor(depth: depth)))"
        case 19: return dice.chance(50) ? ":starts-at(\(anchor(depth: depth)))" : ":ends-at(\(anchor(depth: depth)))"
        case 20: return ":top-level"
        case 21: return ":dangling"
        case 23: return ":hefty"
        case 24: return ":uneven"
        case 25, 26: return ":as-drawn(\(query(depth: depth - 1)))"
        case 22: return scoped ? [":scope-start", ":scope-end", ":scope"][dice.below(3)] : ":gifted"
        default: return ":connected-to(\(anchor(depth: depth)))"
        }
    }
    func query(depth: Int) -> String {
        let head: String
        switch dice.below(10) {
        case 0: head = "\"\(names[dice.below(names.count)])\""
        case 1: head = ids.isEmpty ? "" : "#\(ids[dice.below(ids.count)].description)"
        case 2, 3, 4: head = ["chore", "tile", "link", "pocket", "corral", "proxy"][dice.below(6)]
        case 5: head = "*"
        default: head = ""
        }
        let count = depth > 0 ? dice.below(4) : dice.below(2)
        var text = head
        for _ in 0..<count {
            let one = test(depth: depth)
            if depth <= 0, one.contains("("), one.contains(":has") || one.contains(":not") || one.contains(":as-drawn") { continue }
            text += one
        }
        return text.isEmpty ? "*" : text
    }
    return query(depth: 2)
}

/// Several names and ids in a list: more anchors than a compound that starts from one shape has candidates, so that its words are
/// answered from the candidates' side.
private func several(_ dice: inout Dice, ids: [ShapeID]) -> String {
    let each = (0..<(2 + dice.below(3))).map { _ in
        dice.chance(50) || ids.isEmpty ? "\"\(names[dice.below(names.count)])\"" : "#\(ids[dice.below(ids.count)].description)"
    }
    return ":is(\(each.joined(separator: ", ")))"
}

/// A query that starts from the shape it is asked about: a word anchored at `:scope` (an edge word, containment, a walk along edges, the
/// ends of its connection), a head before it and tests after it.
private func scopedQuery(_ dice: inout Dice, ids: [ShapeID]) -> String {
    func other() -> String { dice.chance(50) || ids.isEmpty ? "\"\(names[dice.below(names.count)])\"" : "#\(ids[dice.below(ids.count)].description)" }
    let finders = [":edge-to(:scope)", ":edge-from(:scope)", ":connected-to(:scope)", ":starts-at(:scope)", ":ends-at(:scope)", ":start-of(:scope)",
                   ":end-of(:scope)", ":between(:scope, \(other()))", ":inside(:scope)", ":downstream-of(:scope)", ":upstream-of(:scope)",
                   ":component-of(:scope)", ":start-of(link:ends-at(:scope))", ":end-of(link:starts-at(:scope))", ":scope-start", ":scope-end",
                   ":scope", ":has(:scope)", ":edge-to(:scope-start)", ":edge-from(:scope-end)", ":inside(:scope):not(:scope)",
                   ":kin-of(:scope)", ":vaguely-kin-of(:scope)", ":edge-to(:edge-to(:scope))", ":downstream-of(:edge-to(:scope))",
                   ":as-drawn(:edge-to(:scope))", ":as-drawn(:edge-from(:scope))", ":as-drawn(:start-of(link:ends-at(:scope)))", ":edge-to(:as-drawn(:edge-to(:scope)))"]
    let tests = ["[caption^=\(["A", "B", "C", "D", "E", "F"][dice.below(6)])]", "[estimate>=\(dice.below(10))]", ":big", ":busy", ":gifted", ":top-level",
                 ":starts(\"\(["A", "B", "C", "D", "E", "F"][dice.below(6)])\")", ":not(:scope)", ":not(chore)", ":inside(corral)", ":inside(pocket)", ":inside(\"\(names[dice.below(names.count)])\")", ":edge-to(\(other()))",
                 ":edge-from(\(other()))", ":kin-of(\(other()))", ":has(link)", ":not([caption])", ":dangling", ":connected-to(chore:big)", "[caption]",
                 ":hefty", ":uneven", ":ends-at(\(several(&dice, ids: ids)))", ":starts-at(\(several(&dice, ids: ids)))", ":edge-to(\(several(&dice, ids: ids)))",
                 ":start-of(\(several(&dice, ids: ids)))", ":between(\(several(&dice, ids: ids)), \(several(&dice, ids: ids)))", ":inside(\(several(&dice, ids: ids)))",
                 ":as-drawn(:edge-to(\(other())))", ":as-drawn(:edge-from(\(several(&dice, ids: ids))))", ":not(:as-drawn(:edge-to(\(other()))))", ":as-drawn(:uneven, :busy)"]
    // One shape, the rest of the compound asked of it alone.
    if dice.chance(20) { return (dice.chance(60) || ids.isEmpty ? ":scope" : "#\(ids[dice.below(ids.count)].description)") + tests[dice.below(tests.count)] }
    if dice.chance(15) { return ":scope \(["chore", "link", "*", "corral", "tile"][dice.below(5)])" }
    if dice.chance(15) { return ":scope > \(["chore", "link", "*", "corral", "tile", "pocket"][dice.below(6)])" }
    var text = ["", "", "chore", "link", "*", "corral", "pocket", "tile", "proxy"][dice.below(9)]
    text += finders[dice.below(finders.count)]
    for _ in 0..<dice.below(3) { text += tests[dice.below(tests.count)] }
    return text
}

// MARK: What an answer is told of

/// What changed between two readers of one file: what every answer asked of the first is told of.
@MainActor private struct Difference {
    /// The shapes written, added, removed or moved to another board: any whose record, container or board is not as it was.
    var changed: Set<ShapeID> = []
    /// The shapes added or removed.
    var present: Set<ShapeID> = []
    /// The shapes put in a place, taken from one, added or removed, and the containers they were directly in and are.
    var places: Set<ShapeID> = []
    /// The ends of the edges added, removed or changed, by type: what Topology tells its followers, which is never what carries one.
    var edges: [EdgeTypeID: Set<ShapeID>] = [:]
    /// Those and the ends of the edges changed as they were drawn, which Topology tells too: what a query that reads them so may go by.
    var drawn: [EdgeTypeID: Set<ShapeID>] = [:]
    /// The names at least one shape's was or is.
    var titles: Set<String> = []
    /// The shapes whose names are not what they were.
    var renamed: Set<ShapeID> = []

    init(from before: QueryReader, to after: QueryReader) throws {
        func inventory(_ reader: QueryReader) -> [ShapeID: (record: AnyShapeRecord, board: BoardID)] {
            var items: [ShapeID: (AnyShapeRecord, BoardID)] = [:]
            reader.topology.forEachShape(inFileOrder: { record, board in items[record.id] = (record, board) })
            return items
        }
        let first = inventory(before), second = inventory(after)
        for (id, was) in first {
            guard let now = second[id] else {
                changed.insert(id)
                present.insert(id)
                places.formUnion([id] + before.topology.ancestors(of: id).prefix(1))
                continue
            }
            if was.0 != now.0 || was.1 != now.1 { changed.insert(id) }
            if was.0.container != now.0.container || was.1 != now.1 { places.formUnion([id] + before.topology.ancestors(of: id).prefix(1) + after.topology.ancestors(of: id).prefix(1)) }
        }
        for id in second.keys where first[id] == nil {
            changed.insert(id)
            present.insert(id)
            places.formUnion([id] + after.topology.ancestors(of: id).prefix(1))
        }
        func moved(_ was: TopologySnapshot, _ now: TopologySnapshot, into ends: inout [EdgeTypeID: Set<ShapeID>]) {
            for edge in Set(was.edges(ofType: .all)).symmetricDifference(now.edges(ofType: .all)) { ends[edge.type, default: []].formUnion([edge.source, edge.target]) }
        }
        moved(before.topology, after.topology, into: &edges)
        drawn = edges
        moved(before.topology.reading(.literal), after.topology.reading(.literal), into: &drawn)
        let named0 = try Difference.names(of: Array(first.keys), in: before), named1 = try Difference.names(of: Array(second.keys), in: after)
        for id in Set(named0.keys).union(named1.keys) where named0[id] != named1[id] { renamed.insert(id) }
        for title in Set(named0.values).union(named1.values) {
            let a = Set(named0.filter { $0.value == title }.keys), b = Set(named1.filter { $0.value == title }.keys)
            if a != b { titles.insert(title) }
        }
    }

    /// Every shape's name, as queries call it.
    static func names(of ids: [ShapeID], in reader: QueryReader) throws -> [ShapeID: String] {
        var found: [String?] = []
        for _ in 0..<3 {
            do throws(QueryReaderStop) {
                found = try reader.names(of: ids)
                break
            } catch {
                guard case .needsMain = error else { throw error }
                reader.answerNow()
            }
        }
        var named: [ShapeID: String] = [:]
        for (id, name) in zip(ids, found) { if let name { named[id] = name } }
        return named
    }

    /// The ends of the edges that changed as `plan` reads them.
    func edges(for plan: QueryPlan) -> [EdgeTypeID: Set<ShapeID>] { plan.text.contains(":as-drawn(") ? drawn : edges }

    /// Why an answer to `plan` that went by `terms` is told of what changed since, if it is; nil if not.
    func tells(_ plan: QueryPlan, _ terms: QueryTerms, after reader: QueryReader) -> String? {
        let met = Set(terms.met), edged = Set(terms.edged), reads = plan.reads
        if !met.isDisjoint(with: changed) { return "a shape it met changed" }
        if !met.isDisjoint(with: places) { return "a shape came to a container it met, or left one" }
        for (type, ends) in edges(for: plan) where reads.reads(type) && !edged.isDisjoint(with: ends) { return "an edge of type \(type.rawValue) changed at an end whose edges it read" }
        if !reads.titles.isDisjoint(with: titles) { return "a name it looks shapes up by came or went" }
        if reads.names, !met.isDisjoint(with: renamed) { return "the name of a shape it met moved" }
        if !reads.ids.isDisjoint(with: present) { return "a shape it names by id came or went" }
        if reader.factMarks(of: plan).moved(since: terms.facts) { return "a fact its words read moved" }
        return nil
    }
}

enum ReaderAnswer {
    case found(QueryTerms)
    case refused

    /// The shapes found, in no order; nil for a refusal.
    var shapes: Set<ShapeID>? {
        if case .found(let terms) = self { Set(terms.ids) } else { nil }
    }
}

@MainActor func askedOf(_ plan: QueryPlan, _ scope: ShapeID?, of reader: QueryReader) -> ReaderAnswer {
    for _ in 0..<4 {
        do throws(QueryReaderStop) {
            return .found(try reader.terms(of: plan, scope: scope))
        } catch {
            switch error {
            case .needsMain: reader.answerNow()
            case .refused, .cancelled: return .refused
            }
        }
    }
    return .refused
}

private struct Ask {
    let text: String
    var scope: ShapeID?
}

// MARK: Every edit of a small file

/// A yard of corrals and pockets with chores beside it, links of two sorts, a proxy, kin and gifts: small enough for every edit of it
/// to be made and every answer asked again.
@MainActor private func smallWorld() throws -> EditorHarness {
    let yard = Yard().file
    let beside: [AnyShapeRecord] = [chore(id(30), caption: "Eve"), chore(id(31), caption: "Fay"), tile(id(32), label: "Tiled"), proxy(id(33), [id(6)]),
                                    link(id(34), id(9), id(5)), link(id(35), id(9), id(33), grade: .hot), link(id(36), id(1), id(8), grade: .loose),
                                    link(id(37), id(30), id(9)), link(id(38), id(8), id(6)),
                                    lens(id(39), asks: "q"), link(id(40), id(39), id(33))]
    let file = CanvasFile(root: CanvasDocument(shapes: yard.root.shapes + beside), children: yard.children)
    let h = try EditorHarness(plugins: worldPlugins(Nicknames()), file: file)
    try require(h.editor.service(Kin.self)).parents = [id(6): [id(9)], id(16): [id(9)], id(8): [id(1)], id(30): [id(31)]]
    try require(h.editor.service(Gifts.self)).given = [id(6), id(30)]
    return h
}

/// Every query the named cases are about, written for a small world.
private let namedQueries = [
    ":scope > chore", ":scope chore", "chore:inside(:scope)", ":inside(:scope)", "chore:inside(:scope):not(:scope)", "chore[estimate>=5]:inside(:scope)",
    ":edge-to(:scope)", "chore:edge-from(:scope)", "link:between(:scope, #\(uuid(9)))", ":start-of(link:ends-at(:scope))", ":end-of(link:starts-at(:scope))",
    ":scope-start", ":scope-end", ":downstream-of(:scope)", "chore:downstream-of(:scope)", ":upstream-of(:scope):not(:scope)", ":component-of(:scope)",
    ":kin-of(:scope)", ":vaguely-kin-of(:scope)", "chore:kin-of(#\(uuid(9))):inside(:scope)", #":starts("G"):inside(:scope)"#, #":edge-to(:scope):starts("A")"#, ":edge-to(:scope):inside(\"Pen\")",
    ":edge-from(:scope):inside(corral)", ":has(:scope)", ":busy:inside(:scope)", ":gifted:inside(:scope)", ":edge-to(:scope):big",
    #""Gamma":inside(:scope)"#, #"#\#(uuid(6)):edge-from(:scope)"#, #":edge-to("Delta"):not(:scope)"#, "link:ends-at(:scope):dangling",
    // Shapes found by their names, then asked of their places and edges.
    #":downstream-of("Gamma")"#, #":upstream-of("Gamma")"#, #":component-of("Gamma")"#, #":edge-to("Gamma")"#, #""Gamma":top-level"#,
    #""Gamma":edge-to("Pen")"#, #""Gamma":connected-to(#\#(uuid(9)))"#, #""Gamma":start-of(link:ends-at(#\#(uuid(6))))"#, #""Gamma":inside("Pen")"#,
    #""Gamma":busy"#, #""Gamma":kin-of(#\#(uuid(9)))"#, #""Gamma":not(:scope)"#,
    // One shape, its words answered from its side: what a connection it carries ends at, and what a word judges it by.
    "#\(uuid(35)):ends-at(:is(\"Gamma\", \"Delta\"))", "#\(uuid(35)):between(:is(#\(uuid(9)), #\(uuid(8))), :is(\"Gamma\", \"Delta\"))", ":end-of(#\(uuid(35)))",
    ":as-drawn(:edge-to(:scope))", "chore:as-drawn(:edge-from(:scope))", ":edge-to(:scope):as-drawn(:edge-from(#\(uuid(9))))", "#\(uuid(35)):as-drawn(:ends-at(#\(uuid(33))))",
    ":as-drawn(:end-of(#\(uuid(35))))", "#\(uuid(33)):as-drawn(:edge-from(:is(\"Delta\", #\(uuid(9)))), :edge-to(:scope))", "#\(uuid(33)):not(:as-drawn(:edge-from(:scope)))",
    "#\(uuid(40)):as-drawn(:uneven)", "#\(uuid(35)):as-drawn(:busy, :uneven)", ":edge-from(:as-drawn(:start-of(#\(uuid(40)))))",
    "#\(uuid(40)):starts-at(:is(\"Gamma\", \"Delta\", \"Eve\"))", "#\(uuid(40)):dangling", "#\(uuid(40)):uneven", "#\(uuid(35)):uneven", "#\(uuid(37)):uneven",
    #""Gamma":hefty"#, "chore:inside(:scope):hefty", "link:ends-at(:scope):uneven", ":scope:top-level", ":scope:inside(:is(\"Pen\", #\(uuid(7))))",
]

/// Every shape of the small world, written once, as every other: each deleted, renamed, written, moved into every container and
/// to every board, restacked, retargeted at every other shape, and a link added between every two.
@MainActor private func everyEdit(_ h: EditorHarness) -> [(String, (EditorHarness) -> Void)] {
    var edits: [(String, (EditorHarness) -> Void)] = []
    var items: [(id: ShapeID, kind: String, board: BoardID)] = []
    h.editor.topology?.snapshot().forEachShape(inFileOrder: { record, board in items.append((record.id, record.kind.rawValue, board)) })
    func commit(_ h: EditorHarness, on board: BoardID, _ body: @escaping (inout Transaction) -> Void) {
        h.editor.transact(on: board) { body(&$0) }
    }
    let corrals = items.filter { $0.kind == "corral" }
    let boards: [BoardID] = [.root] + items.filter { $0.kind == "pocket" }.map { BoardID(owner: $0.id) }
    for item in items {
        edits.append(("delete \(item.kind) \(short(item.id))", { h in commit(h, on: item.board) { $0.delete([item.id]) } }))
        edits.append(("restack \(item.kind) \(short(item.id))", { h in commit(h, on: item.board) { $0.bringToFront(item.id) } }))
        if item.kind != "link", item.kind != "proxy", item.kind != "tile" {
            edits.append(("rename \(item.kind) \(short(item.id))", { h in commit(h, on: item.board) { $0.update(item.id) { $0[Caption.self] = "Gamma" } } }))
            edits.append(("unname \(item.kind) \(short(item.id))", { h in commit(h, on: item.board) { $0.update(item.id) { $0[Caption.self] = nil } } }))
        }
        if item.kind == "chore" {
            edits.append(("estimate \(short(item.id))", { h in commit(h, on: item.board) { $0.update(item.id, as: Chore.self) { $0.props.estimate = 9 } } }))
            edits.append(("unestimate \(short(item.id))", { h in commit(h, on: item.board) { $0.update(item.id, as: Chore.self) { $0.props.estimate = 0 } } }))
        }
        for holder in corrals where holder.board == item.board && holder.id != item.id {
            edits.append(("move \(item.kind) \(short(item.id)) into corral \(short(holder.id))", { h in
                if let topology = h.editor.topology?.snapshot(), topology.isInside(holder.id, item.id) { return }
                commit(h, on: item.board) { $0.setContainer(item.id, to: holder.id) }
            }))
        }
        edits.append(("move \(item.kind) \(short(item.id)) out of its container", { h in commit(h, on: item.board) { $0.setContainer(item.id, to: nil) } }))
        for board in boards where board != item.board {
            edits.append(("move \(item.kind) \(short(item.id)) to \(board.owner.map { "pocket \(short($0))'s board" } ?? "the top board")", { h in
                if let owner = board.owner, owner == item.id || (h.editor.topology?.snapshot().isInside(owner, item.id) ?? false) { return }
                h.editor.transact { _ = $0.move([item.id], from: item.board, to: board) }
            }))
        }
        if item.kind == "link" {
            for other in items where other.kind != "link" {
                edits.append(("link \(short(item.id)) from \(short(other.id))", { h in commit(h, on: item.board) { $0.update(item.id, as: Link.self) { $0.props.from = other.id } } }))
                edits.append(("link \(short(item.id)) to \(short(other.id))", { h in commit(h, on: item.board) { $0.update(item.id, as: Link.self) { $0.props.to = other.id } } }))
            }
            edits.append(("grade link \(short(item.id)) hot", { h in commit(h, on: item.board) { $0.update(item.id) { $0[Grade.self] = .hot } } }))
            edits.append(("grade link \(short(item.id)) loose", { h in commit(h, on: item.board) { $0.update(item.id) { $0[Grade.self] = .loose } } }))
        }
        if item.kind == "link" { edits.append(("free link \(short(item.id))'s end", { h in commit(h, on: item.board) { $0.update(item.id, as: Link.self) { $0.props.to = nil } } })) }
        if item.kind == "corral" { edits.append(("turn corral \(short(item.id)) into a chore", { h in commit(h, on: item.board) { $0.turn(item.id, into: Chore(unit)) } })) }
        if item.kind == "chore" { edits.append(("turn chore \(short(item.id)) into a corral", { h in commit(h, on: item.board) { $0.turn(item.id, into: Corral(unit)) } })) }
        if item.kind == "lens" {
            for other in items where other.kind != "link" {
                edits.append(("lens \(short(item.id)) is told \(short(other.id))", { h in h.editor.topology?.provide([item.id: provided("q", [other.id])]) }))
            }
        }
        if item.kind == "proxy" {
            for other in items where other.kind == "chore" {
                edits.append(("proxy \(short(item.id)) stands for \(short(other.id))", { h in
                    commit(h, on: item.board) { $0.update(item.id, as: Proxy.self) { $0.props.stands = [Citation(other.id)] } }
                }))
                edits.append(("proxy \(short(item.id)) stands for \(short(other.id)) too", { h in
                    commit(h, on: item.board) { $0.update(item.id, as: Proxy.self) { $0.props.stands.append(Citation(other.id)) } }
                }))
                edits.append(("flag \(short(other.id)), which no proxy may stand for", { h in commit(h, on: other.board) { $0.update(other.id) { $0[Flagged.self] = true } } }))
            }
            edits.append(("proxy \(short(item.id)) stands for nothing", { h in commit(h, on: item.board) { $0.update(item.id, as: Proxy.self) { $0.props.stands = [] } } }))
        }
    }
    let linkable = items.filter { $0.kind != "link" }
    for (index, from) in linkable.enumerated() {
        for to in [linkable[0], from, linkable[(index * 7 + 3) % linkable.count], linkable[(index * 3 + 1) % linkable.count], linkable[(index + 5) % linkable.count]] {
            edits.append(("add link \(short(from.id)) to \(short(to.id))", { h in
                h.editor.transact { $0.insert(link(id(900), from.id, to.id)) }
            }))
        }
        edits.append(("add chore beside \(short(from.id))", { h in
            let target = from.board
            let made = chore(id(901), caption: "Gamma", Chore(unit, estimate: 7))
            let record = from.kind == "corral" ? held(made, in: from.id) : made
            commit(h, on: target) { $0.insert(record) }
        }))
    }
    edits.append(("kin of 5", { h in h.editor.service(Kin.self)?.parents[id(5)] = [id(6)] }))
    edits.append(("kin of 6 is nothing", { h in h.editor.service(Kin.self)?.parents[id(6)] = nil }))
    edits.append(("gift 8", { h in h.editor.service(Gifts.self)?.given.insert(id(8)) }))
    return edits
}

@MainActor let readsExhaustiveTests = Suite("What a reader's answer went by, in a small file", [
    test("every query the named cases are about, of several shapes, is told of every edit of a small file that changes its answer") {
        var asked = 0, differed = 0, wide = 0
        let probe = try smallWorld()
        let edits = everyEdit(probe)
        let scopes = [5, 6, 9, 33].map(id)
        for view: EdgeView in [.resolved, .literal] {
            // What every edit changes is told of what the file answered before it: asked once.
            let first = try takeUp(probe, edges: view)
            var pairs: [(plan: QueryPlan, scope: ShapeID, was: QueryTerms)] = []
            for text in namedQueries {
                guard case .success(let plan) = first.plan(text, binding: .scope) else { continue }
                for scope in text.contains(":scope") ? scopes : [scopes[0]] {
                    guard case .found(let terms) = askedOf(plan, scope, of: first) else { continue }
                    pairs.append((plan, scope, terms))
                }
            }
            // Links are retargeted in many ways, each as another: in the literal view, where nothing is forwarded, a few are enough.
            for (index, (name, edit)) in edits.enumerated()
            where view == .resolved ? index % 2 == 0 || !name.contains("link") : index % 8 == 0 || ["proxy", "delete", "turn"].contains(where: name.contains) {
                // A commit is undone for the next edit; what no commit carries (kin, gifts, what a lens is told) is made in a file of its own.
                let uncommitted = ["kin ", "gift ", "lens "].contains(where: name.hasPrefix)
                let h = uncommitted ? try smallWorld() : probe, revision = h.editor.revision
                edit(h)
                defer { if !uncommitted, h.editor.revision != revision { h.editor.undo() } }
                let second = try takeUp(h, edges: view)
                let difference = try Difference(from: first, to: second)
                for (index, pair) in pairs.enumerated() {
                    if pair.was.isWide { wide += 1; continue }
                    // One told of the edit may differ or not: a few are asked, to know that they do.
                    if pair.plan.reads.facts.isEmpty, index % 6 != 0, difference.tells(pair.plan, pair.was, after: second) != nil { continue }
                    guard case .success(let plan) = second.plan(pair.plan.text, binding: .scope),
                          case let now = askedOf(plan, pair.scope, of: second) else { continue }
                    asked += 1
                    guard now.shapes != Set(pair.was.ids) else { continue }
                    differed += 1
                    expect(difference.tells(pair.plan, pair.was, after: second) != nil,
                           "\(pair.plan.text) of \(short(pair.scope)) in the \(view) view, after \(name): went from \(pair.was.ids.map(short)) to \(now.shapes.map { $0.map(short).sorted().description } ?? "a refusal"), met \(pair.was.met.map(short).sorted()), and nothing it was told of changed")
                }
            }
        }
        expect(differed > 300, "enough answers differ: \(differed) of \(asked), \(wide) wide, of \(edits.count) edits")
    },
])

// MARK: As a batch answers

@MainActor let readerParityTests = Suite("A reader and a batch", [
    test("a reader answers what a batch of the same requests does, in the same order, and refuses what it refuses, asked one at a time") {
        var same = 0, refusals = 0
        for seed in 1...6 as ClosedRange<UInt64> {
            let world = try World(seed: seed)
            var dice = Dice(state: seed &* 7_919)
            let every = world.inventory().map(\.id)
            let view: EdgeView = seed % 2 == 0 ? .literal : .resolved
            var requests: [QueryMatchRequest] = []
            for _ in 0..<160 {
                let scoped = dice.chance(80)
                let text = scoped ? [scopedQuery(&dice, ids: every), randomQuery(&dice, scoped: true), extraQuery(&dice, scoped: true, ids: every)][dice.below(3)]
                    : (dice.chance(50) ? randomQuery(&dice, scoped: false) : extraQuery(&dice, scoped: false, ids: every))
                requests.append(QueryMatchRequest(text, scope: scoped ? every[dice.below(every.count)] : nil, edges: view))
            }
            let answers = try batched(requests, on: world.h)
            let reader = try takeUp(world.h, edges: view)
            for (request, answer) in zip(requests, answers) {
                let scope = request.scope?.shape
                let context = "seed \(seed): \(request.text) of \(scope.map { String(short($0)) } ?? "nothing")"
                switch (answer, reader.plan(request.text, binding: scope == nil ? nil : .scope)) {
                case (.success(let matches), .success(let plan)):
                    guard case .found(let terms) = askedOf(plan, scope, of: reader) else {
                        expect(false, "\(context) is refused by the reader")
                        continue
                    }
                    expectEqual(terms.ids, matches.ids, context)
                    same += 1
                case (.failure(let batchRefusal), .success(let plan)):
                    guard case .refused = askedOf(plan, scope, of: reader) else {
                        expect(false, "\(context) is refused by the batch (\(batchRefusal.reason)), not by the reader")
                        continue
                    }
                    refusals += 1
                case (.failure, .failure):
                    refusals += 1
                case (.success, .failure(let error)):
                    expect(false, "\(context): the reader refuses a plan the batch answers: \(error)")
                }
            }
        }
        expect(same > 400, "answers compared: \(same), refusals \(refusals)")
    },
])

// MARK: Random edits

@MainActor let readsPropertyTests = Suite("What a reader's answer went by", [
    test("an answer that differs after a random edit is one the first answer was told of, in random files asked random queries") {
        var rounds = 0, compared = 0, differed = 0, wide = 0, asks = 0, rechecked = 0, declined = 0, narrowCompared = 0, narrowDiffered = 0, refusals = 0
        var reasons: [String: Int] = [:]
        for seed in 1...8 as ClosedRange<UInt64> {
            let world = try World(seed: seed)
            var dice = Dice(state: seed &* 104_729)
            let view: EdgeView = seed % 2 == 0 ? .literal : .resolved
            var every = world.inventory().map(\.id)
            var reader = try takeUp(world.h, edges: view)
            // Queries that read something: most of them go by some shapes, a few by every shape.
            var pairs: [Ask] = [], before: [ReaderAnswer?] = [], plans: [String: QueryPlan] = [:]
            /// A query of a shape that is answered, going by some shapes unless `wide` says it may go by every one; nil for dice that made none.
            @MainActor func anAsk(of reader: QueryReader, wide: Bool) -> (Ask, QueryTerms)? {
                let scoped = dice.chance(85)
                let text: String
                if !scoped {
                    text = dice.chance(50) ? randomQuery(&dice, scoped: false) : extraQuery(&dice, scoped: false, ids: every)
                } else {
                    switch dice.below(5) {
                    case 0: text = randomQuery(&dice, scoped: true)
                    case 1: text = extraQuery(&dice, scoped: true, ids: every)
                    default: text = scopedQuery(&dice, ids: every)
                    }
                }
                let pair = Ask(text: text, scope: scoped ? every[dice.below(every.count)] : nil)
                guard case .success(let plan) = reader.plan(pair.text, binding: pair.scope == nil ? nil : .scope),
                      case .found(let terms) = askedOf(plan, pair.scope, of: reader), wide || !terms.isWide else { return nil }
                plans[pair.text] = plan
                return (pair, terms)
            }
            while pairs.count < 45 {
                guard let (pair, terms) = anAsk(of: reader, wide: pairs.count < 6) else { continue }
                pairs.append(pair)
                before.append(.found(terms))
            }
            for round in 1...150 {
                rounds += 1
                // Two queries make way for others, and those whose names or ids are gone.
                for index in pairs.indices where dice.below(pairs.count) < 2 || before[index]?.shapes == nil {
                    guard let (pair, terms) = anAsk(of: reader, wide: dice.chance(10)) else { continue }
                    pairs[index] = pair
                    before[index] = .found(terms)
                }
                var focus: [ShapeID] = []
                for case .found(let terms)? in before.filter({ if case .found(let terms)? = $0 { !terms.isWide } else { false } }).shuffled(using: &dice).prefix(2) {
                    focus += terms.met + terms.ids
                }
                let described = world.edit(focusing: focus)
                let after = try takeUp(world.h, edges: view)
                let difference = try Difference(from: reader, to: after)
                every = world.inventory().map(\.id)
                var next: [ReaderAnswer?] = []
                for (index, pair) in pairs.enumerated() {
                    // A scope that is gone is asked of another shape, with nothing to compare with.
                    var scope = pair.scope
                    var fresh = false
                    if let was = scope, !every.contains(was) {
                        scope = every[dice.below(every.count)]
                        pairs[index].scope = scope
                        fresh = true
                    }
                    guard case .success(let plan) = after.plan(pair.text, binding: scope == nil ? nil : .scope) else {
                        // A shape the text names by id is gone, or of a kind the text can't be asked of.
                        if !fresh, case .found(let was)? = before[index], !was.isWide, let old = plans[pair.text] {
                            refusals += 1
                            expect(difference.tells(old, was, after: after) != nil,
                                   "seed \(seed), round \(round): \(pair.text) of \(scope.map { String(short($0)) } ?? "nothing") in the \(view) view, after: \(described): the text is refused, and nothing it was told of changed")
                        }
                        next.append(nil)
                        continue
                    }
                    plans[pair.text] = plan
                    let now = askedOf(plan, scope, of: after)
                    next.append(now)
                    asks += 1
                    let sentence = "seed \(seed), round \(round): \(pair.text) of \(scope.map { String(short($0)) } ?? "nothing") in the \(view) view, after: \(described)"
                    if !fresh, case .found(let was)? = before[index], !was.isWide, case .refused = now {
                        refusals += 1
                        expect(difference.tells(plan, was, after: after) != nil, "\(sentence): went from \(was.ids.map(short)) to a refusal, met \(was.met.map(short).sorted()), and nothing it was told of changed")
                    }
                    guard !fresh, case .found(let was)? = before[index], case .found(let terms) = now else { continue }
                    if terms.isWide { wide += 1 }
                    compared += 1
                    let differs = Set(was.ids) != Set(terms.ids)
                    if differs { differed += 1 }
                    guard !was.isWide else { continue }
                    narrowCompared += 1
                    if differs { narrowDiffered += 1 }
                    let told = difference.tells(plan, was, after: after)
                    let context = sentence
                    if differs {
                        reasons[told ?? "none", default: 0] += 1
                        expect(told != nil, "\(context): the answer went from \(was.ids.map(short)) to \(terms.ids.map(short)), met \(was.met.map(short).sorted()), and nothing it was told of changed")
                    }
                    // What changed was nothing but the records of some shapes: the answer for them alone is what is now, or says to ask whole.
                    let shapes = difference.changed
                    guard !shapes.isEmpty, difference.places.isEmpty, difference.edges(for: plan).isEmpty, difference.present.isEmpty, difference.titles.isEmpty,
                          !after.factMarks(of: plan).moved(since: was.facts) else { continue }
                    var again: Set<ShapeID>?
                    for _ in 0..<4 {
                        do throws(QueryReaderStop) {
                            again = try after.recheck(shapes, of: plan, scope: scope, since: was)
                            break
                        } catch {
                            guard case .needsMain = error else { break }
                            after.answerNow()
                        }
                    }
                    if let again {
                        rechecked += 1
                        expectEqual(Set(was.ids).subtracting(shapes).union(again), Set(terms.ids), "\(context): rechecking \(shapes.map(short).sorted())")
                    } else {
                        declined += 1
                    }
                }
                before = next
                reader = after
            }
        }
        expect(narrowDiffered > 100, "enough answers that go by some shapes differ for the test to say something: \(narrowDiffered) of \(narrowCompared), \(differed) of \(compared) in all")
        expect(wide < compared / 2, "and most are not wide: \(wide) of \(compared) are")
        expect(rechecked > 400, "and some are rechecked: \(rechecked), \(declined) said to ask whole")
        expect(refusals > 10, "and some answers became refusals: \(refusals)")
        expect(reasons.count >= 5, "by every sort of change: \(reasons.keys.sorted()) of \(rounds) rounds, \(asks) answers asked")
    },
])
