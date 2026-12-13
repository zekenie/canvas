@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import TestKit

// A file changed at random, from a seed: shapes typed on, given types and taken from them, put in places and on other boards, joined
// by arrows, renamed, deleted and brought back; types whose fields and formulas change under them. Few names and few shapes, so
// formulas read each other, go round and break all the time.

@MainActor
struct Wanderer {
    let h: EditorHarness
    /// The day it is, which turns now and then.
    let clock: Clock
    var random: SplitMix64
    /// The last steps it took, by name.
    var last: String { steps.suffix(6).joined(separator: ", ") }
    private var steps: [String] = []
    /// The file as it was now and then, to be put back whole.
    private var files: [CanvasFile] = []
    private var made = 0

    init(_ h: EditorHarness, clock: Clock, seed: UInt64) {
        self.h = h
        self.clock = clock
        random = SplitMix64(state: seed)
        // Every type gives each of the names formulas are made of, so most formulas find what they name.
        for type in types {
            update(type.id) { record in
                let given = Set(record[Recipes.self]?.fields.map(\.key) ?? [])
                record[Recipes.self]?.fields += Self.slots.filter { !given.contains($0) }.map { Recipe.Field(key: $0, label: $0, kind: $0 == "done" ? .yesNo : .any) }
            }
        }
    }

    private mutating func number(_ bound: Int) -> Int { bound > 0 ? Int(random.next() % UInt64(bound)) : 0 }
    private mutating func pick<T>(_ items: [T]) -> T? { items.isEmpty ? nil : items[number(items.count)] }
    private mutating func one<T>(of items: [T]) -> T { items[number(items.count)] }
    private mutating func chance(_ percent: Int) -> Bool { number(100) < percent }
    private mutating func newID() -> ShapeID {
        made += 1
        return id(1_000 + made)
    }

    // MARK: What there is

    private var records: [AnyShapeRecord] { Goods.records(in: h.editor) }
    private var types: [AnyShapeRecord] { Goods.types(in: h.editor) }
    private var notes: [AnyShapeRecord] { records.filter { $0[Recipes.self] == nil } }
    private var boxes: [AnyShapeRecord] { notes.filter { $0.kind != Link.kind } }
    private var links: [AnyShapeRecord] { records.filter { $0.kind == Link.kind } }

    private static let slots = ["cost", "total", "share", "state", "done", "due"]
    /// Some so many have that one is always there, some so few that it comes and goes.
    private static let captions = ["Alpha", "Beta", "Acme", "Gamma", "Plan", "Order", "Customer"]
    private static let rare = ["Dune", "Ember", "Fjord"]
    private static let labels = ["cost", "Total cost", "share", "state", "done", "due day"]

    // MARK: Formulas

    private mutating func query() -> String {
        switch number(56) {
        case 0: "chore"
        case 1: "tile"
        case 2: "corral > chore"
        case 3: "pocket chore"
        case 4: "chore:heavy"
        case 5: "chore:audited"
        case 6: "corral:has(> chore)"
        case 7: "chore:not(:edge-to(*, wire))"
        case 8: "[caption^=A]"
        case 9: "link:ends-at(:scope)"
        case 10: ":edge-to(:scope, wire)"
        case 11: ":edge-from(:scope, wire)"
        case 12, 13: pick(types).map { ":edge-to(#\($0.id.rawValue.uuidString), sort)" } ?? "chore"
        case 14: ":kin"
        case 15: ":scope chore"
        case 16: pick(records).map { "#\($0.id.rawValue.uuidString)" } ?? "chore"
        case 17: "link:dangling(wire)"
        case 18: ":sorted-as(\(title()))"
        case 19, 20: "chore:inside(\(title()))"
        case 21: "chore:inside(\(pick(boxes).map { "#\($0.id.rawValue.uuidString)" } ?? title()))"
        case 22, 23: ":edge-to(\(title()), wire)"
        case 24: "chore:not(\(title()))"
        case 25, 26: "chore:east"
        case 27: "link:starts-at(:scope)"
        case 28: ":edge-to(:scope, wire):east"
        case 29: "corral:has(chore)"
        case 30: ":scope:has(> chore)"
        case 31: "chore:not(:inside(corral))"
        case 32, 33: "corral:not(\(pick(boxes.filter { $0.kind == Corral.kind }).map { "#\($0.id.rawValue.uuidString)" } ?? title())) chore"
        case 34: "chore[caption^=A]"
        case 35: ":edge-to(corral, wire)"
        case 36: ":downstream-of(:scope, wire)"
        case 37, 38: ":edge-to(*, flag)"
        case 39: "chore:inside(:scope)"
        case 40: ":edge-to(:scope, wire):kin"
        case 43: "chore:namesake"
        case 44: ":edge-to(:scope, wire):namesake"
        case 45, 46: pick(types).map { ":is-of(#\($0.id.rawValue.uuidString))" } ?? "chore"
        case 47: ":is-of(\(title()))"
        case 48: ":is-of(:scope)"
        case 49, 50: ":edge-to(:scope, wire):is-of(*)"
        case 51: pick(types).map { "link:is-of(#\($0.id.rawValue.uuidString)):ends-at(:scope)" } ?? "link:is-of(\(title())):ends-at(:scope)"
        case 41, 42: "link:not(:ends-at(\(title())))"
        default: title()
        }
    }

    private mutating func title() -> String { "\"\(one(of: Self.captions + Self.rare + Self.rare))\"" }

    /// Mostly the name of a value some type gives, as the type writes it; now and then a word every shape has, or nobody's.
    private mutating func name() -> String {
        if chance(8) { return one(of: ["Title", "color"]) }
        if chance(3) { return one(of: ["Total cost", "due day", "nonesuch"]) }
        return pick(types.flatMap { $0[Recipes.self]?.fields.map(\.label) ?? [] }) ?? one(of: Self.slots)
    }

    private mutating func shapes(_ depth: Int) -> String {
        var text = switch number(8) {
        case 0: "inside"
        case 1: "incoming"
        case 2: "outgoing"
        case 3: "parent"
        case 4: one(of: ["orders", "alphas", "customers", "leads to", "Placed by", "betas"])
        default: "{\(query())}"
        }
        if chance(15) { text += "[" + test(depth + 1) + "]" }
        if chance(8) { text += "." + one(of: ["inside", "incoming", "outgoing", "parent", "orders", "from", "to"]) }
        if chance(8) { text = one(of: ["incoming", "outgoing", "orders"]) + ".arrow" }
        if chance(5) { text = one(of: ["from", "to", "me.from", "{link:ends-at(:scope)}.from", "{link:dangling(wire)}.to"]) }
        if chance(6) { text = "sort(\(text), \(name()))" }
        return text
    }

    private mutating func test(_ depth: Int) -> String {
        switch number(6) {
        case 0: "\(name()) > \(number(20))"
        case 5: "arrow.cost > \(number(5))"
        case 1: "done"
        case 2: "state = 'East'"
        case 3: "not done"
        default: "cost = \(value(depth + 1))"
        }
    }

    private mutating func value(_ depth: Int) -> String {
        let bound = depth > 3 ? 4 : 14
        return switch number(bound) {
        case 0: String(number(30))
        case 1: one(of: ["'East'", "'red'", "yes", "no", "2026-12-20", "blank", "'blue'"])
        case 2, 3: name()
        case 4, 5: "sum(\(shapes(depth)).\(name()))"
        case 6: "count(\(shapes(depth)))"
        case 7: "\(one(of: ["avg", "max", "min", "first", "last", "count"]))(\(shapes(depth)).\(name()))"
        case 8: "\(value(depth + 1)) \(one(of: ["+", "-", "*", "/", "&", "=", "<", "and", "or"])) \(value(depth + 1))"
        case 9: "if(\(test(depth)), \(value(depth + 1)), \(value(depth + 1)))"
        case 10: "\(shapes(depth)).\(name())"
        case 11: "join(\(shapes(depth)).title, ', ')"
        case 12: "today"
        default: "(\(value(depth + 1)))"
        }
    }

    /// So many in a hundred say what can't be read or what nothing is.
    mutating func formula(broken: Int = 8) -> String {
        chance(broken) ? one(of: ["cost +", "sum(cost", "nope(cost)", "{zebra}.cost", "cost cost", "{"]) : value(0)
    }

    /// The shapes its names mean, as whoever writes a formula has them kept: as the service says, or some of its titles, each the
    /// first that is called so.
    private mutating func names(in text: String) -> [String: ShapeID] {
        if chance(40) { return h.formulas.bound(FormulaText(text), for: FormulaNamesKey(pick(types).map { [$0.id] } ?? [])).names }
        var names: [String: ShapeID] = [:]
        for caption in Self.captions + Self.rare where text.contains("\"\(caption)\"") && chance(70) {
            names[caption] = records.first { Goods.folded(($0.props as? Tile)?.label ?? $0[Caption.self]) == caption }?.id
        }
        return names
    }

    private mutating func typed() -> JSONValue? {
        switch number(8) {
        case 0: nil
        case 1: .bool(chance(50))
        case 2: .string(one(of: ["East", "West", "", "soon"]))
        case 3: "2026-12-24"
        case 4: .null
        default: .number(Double(number(40)))
        }
    }

    private mutating func field(_ given: Int? = nil) -> Recipe.Field {
        let place = given ?? number(Self.slots.count), formula = chance(given == nil ? 60 : 35) ? formula() : nil
        return Recipe.Field(key: Self.slots[place], label: chance(50) ? Self.slots[place] : Self.labels[place],
                            kind: one(of: [.number, .number, .number, .any, .any, .yesNo, .choice, .text, .day]), formula: formula,
                            names: formula.map { names(in: $0) } ?? [:])
    }

    // MARK: Changes

    /// Changes one thing, in a step of its own.
    mutating func change() {
        func say(_ what: String, _ id: ShapeID? = nil) { steps.append(what + (id.map { " #\($0.rawValue.uuidString.suffix(3))" } ?? "")) }
        if chance(3) { files.append(h.editor.file) }
        if chance(4) { say("ring"); return ring() }
        if chance(3) { if let box = pick(boxes) { say("turned", box.id); turn(box.id) }; return }
        switch number(34) {
        case 31: say("another day"); clock.day = decemberDay.later(number(3)); h.formulas.dayMayHaveChanged()
        case 32: if let note = pick(notes) { say("nothing of", note.id); update(note.id) { _ in } }
        case 0...5: if let note = pick(notes) { say("types on", note.id); write(typed(), in: one(of: Self.slots), of: note.id) }
        case 6, 7: if let note = pick(notes) { say("formula on", note.id); give(note.id, chance(70) ? formula(broken: 25) : nil, in: one(of: Self.slots + [TintFormulas.kept])) }
        case 8, 9: if let type = pick(types) { say("type changed", type.id); recast(type.id) }
        case 10, 11: if let note = pick(notes) { say("types of", note.id); sort(note.id) }
        case 12, 13: say("link"); connect()
        case 14, 15: if let link = pick(links) { say("link moved", link.id); retarget(link.id) }
        case 16, 17: say("added"); add()
        case 18: if let record = pick(records) { say("deleted", record.id); delete([record.id]) }
        case 19: if let place = pick(boxes) { say("put in a place", place.id); put(place.id) }
        case 20: if let note = pick(boxes) { say("to another board", note.id); crossBoards(note.id) }
        case 21, 22: if let record = pick(records) { say("renamed", record.id); rename(record.id) }
        case 33: if let buoy = pick(notes.filter { $0.kind == Buoy.kind }) {
            say("stands for", buoy.id)
            let shapes = cited()
            h.editor.transact { $0.update(inFile: buoy.id, as: Buoy.self) { $0.props.stands = shapes.map(Citation.init) } }
        }
        case 23: if let record = pick(records) { say("stacked", record.id); restack(record.id) }
        case 24: if let note = pick(notes.filter { $0.kind == Chore.kind }) { say("marked", note.id); mark(note.id) }
        case 25: if h.editor.canUndo { say("undo"); h.editor.undo() }
        case 26: if h.editor.canRedo { say("redo"); h.editor.redo() } else if h.editor.canUndo { say("undo"); h.editor.undo() }
        case 27: if let note = pick(notes) { say("tinted", note.id); tint(note.id) }
        case 28: if let note = pick(boxes) { say("nudged", note.id); nudge(note.id) }
        case 29: if chance(25), let file = pick(files) { say("another file"); h.editor.replaceFile(with: file) }
        default: if let owner = pick(records.filter { $0.kind == Pocket.kind }) { say("board of", owner.id); h.enter(owner.id) } else { h.editor.showBoard(.root) }
        }
    }

    private func update(_ id: ShapeID, _ body: (inout AnyShapeRecord) -> Void) { h.editor.transact { $0.update(inFile: id, body) } }

    private func write(_ value: JSONValue?, in slot: String, of id: ShapeID) { h.type(value, in: slot, of: id) }

    private mutating func give(_ id: ShapeID, _ formula: String?, in slot: String) {
        h.give(formula, names: formula.map { names(in: $0) } ?? [:], in: slot, of: id)
    }

    /// Formulas that read each other round: by name, by color, by a part that is the same for every shape.
    private mutating func ring() {
        let notes = notes.filter { $0.kind == Chore.kind }, count = 1 + number(4), way = number(4), slot = way == 1 ? TintFormulas.kept : one(of: ["cost", "total"])
        guard notes.count > count else { return }
        let start = number(notes.count), round = (0 ..< count).map { notes[(start + $0) % notes.count].id }
        for (place, id) in round.enumerated() {
            let next = "{#\(round[(place + 1) % count].rawValue.uuidString)}"
            give(id, way == 1 ? "if(\(next).color = 'red', 'blue')" : way == 2 ? "sum({chore}.\(slot)) + 1" : "\(next).\(slot) + 1", in: slot)
        }
    }

    private mutating func recast(_ id: ShapeID) {
        let new = field(), other = field(), tint = chance(20) ? one(of: TintFormulas.colors + ["mauve"]) : nil, formula = formula(), way = number(16)
        update(id) { record in
            var recipe = record[Recipes.self] ?? Recipe()
            let place = recipe.fields.firstIndex { $0.key == new.key }
            switch way {
            case 0: if let place { recipe.fields.remove(at: place) }
            case 1: recipe.tint = tint
            case 2: recipe.tintFormula = recipe.tintFormula == nil ? formula : nil
            case 3: if let place { recipe.fields[place].formula = nil }
            case 4: if let place { recipe.fields[place].label = other.label }
            case 5: recipe.relates.toggle()
            case 6: recipe.checks[other.key] = recipe.checks[other.key] == nil ? formula : nil
            default: if let place { recipe.fields[place] = new } else { recipe.fields.append(new) }
            }
            record[Recipes.self] = recipe
        }
    }

    private mutating func sort(_ id: ShapeID) {
        let types = types.map(\.id), one = pick(types), clears = chance(25)
        update(id) { record in
            var sorts = record[Sorts.self] ?? []
            if let one { if let place = sorts.firstIndex(of: one) { sorts.remove(at: place) } else { sorts.append(one) } }
            record[Sorts.self] = clears ? nil : sorts
        }
    }

    private mutating func connect() {
        let board = one(of: boardsShown()), here = h.editor.file[board].shapes.filter { $0.kind != Link.kind }.map(\.id)
        guard var from = pick(here), var to = pick(here) else { return }
        // Now and then an end of a relationship.
        if chance(15), let relationship = pick(types.filter { $0[Recipes.self]?.relates == true }), let type = pick(types) {
            (from, to) = chance(50) ? (type.id, relationship.id) : (relationship.id, type.id)
        }
        // Now and then beside one there is, from and to the same two.
        if chance(30), let other = pick(h.editor.file[board].shapes.compactMap({ $0.props as? Link })), let start = other.from, let end = other.to { (from, to) = (start, end) }
        let link = record(newID(), Link(from: from, to: to), of: chance(60) ? pick(types).map { [$0.id] } ?? [] : [], chance(40) ? ["cost": .number(Double(number(9)))] : [:])
        h.editor.transact(on: board) { $0.insert(link) }
    }

    private func boardsShown() -> [BoardID] { Array(h.editor.file.everyBoard).filter { !h.editor.file[$0].shapes.isEmpty } + [.root] }

    private mutating func retarget(_ id: ShapeID) {
        guard let board = h.editor.file.board(containing: id) else { return }
        let here = h.editor.file[board].shapes.filter { $0.kind != Link.kind }.map(\.id), end = pick(here), isStart = chance(50), lets = chance(10)
        h.editor.transact { transaction in
            transaction.update(inFile: id, as: Link.self) { link in
                if isStart { link.props.from = lets ? nil : end } else { link.props.to = lets ? nil : end }
            }
        }
    }

    private mutating func add() {
        let frame = CGRect(x: number(40) * 120, y: number(10) * 90, width: 100, height: 60), caption = chance(80) ? one(of: Self.captions) : nil
        let sorts = chance(70) ? pick(types).map { [$0.id] } ?? [] : [], values: [String: JSONValue] = chance(60) ? ["cost": .number(Double(number(30)))] : [:]
        let board = one(of: boardsShown()), own: [String: String] = chance(25) ? [one(of: Self.slots): formula()] : [:]
        let place = pick(h.editor.file[board].shapes.filter { $0.kind == Corral.kind }).map(\.id), isInPlace = chance(40)
        let new: AnyShapeRecord = switch number(10) {
        case 8, 9: record(newID(), Buoy(frame, for: cited()), caption, of: sorts, values, own: own)
        case 0: record(newID(), Corral(frame), caption, of: sorts, values, own: own)
        case 1: record(newID(), Pocket(frame), caption, of: sorts, values, own: own)
        case 2: record(newID(), Tile(frame, label: caption ?? ""), of: sorts, values, own: own)
        case 3: types.count < 4 ? type(newID(), caption ?? "Type", Self.slots.indices.map { field($0) }, relates: chance(30)) : record(newID(), Chore(frame), caption, of: sorts, values, own: own)
        default: record(newID(), Chore(frame, estimate: number(10)), caption, of: sorts, values, own: own)
        }
        h.editor.transact(on: board) { transaction in
            transaction.insert(new)
            if board == h.editor.board, isInPlace, let place { transaction.setContainer(new.id, to: place) }
        }
    }

    /// What a buoy stands for: one shape mostly, now and then another buoy or a type.
    private mutating func cited() -> [ShapeID] { (0 ..< one(of: [0, 1, 1, 1, 2, 3])).compactMap { _ in pick(chance(90) ? boxes : records)?.id } }

    private func delete(_ ids: Set<ShapeID>) { h.editor.transact { $0.delete(inFile: ids) } }

    private mutating func put(_ id: ShapeID) {
        let here = h.editor.document.shapes
        guard here.contains(where: { $0.id == id }) else { return }
        let place = pick(here.filter { $0.kind == Corral.kind && $0.id != id })?.id, leaves = chance(40)
        h.editor.transact { $0.setContainer(id, to: leaves ? nil : place) }
    }

    private mutating func crossBoards(_ id: ShapeID) {
        guard let from = h.editor.file.board(containing: id), let to = pick(boardsShown().filter { $0 != from }) else { return }
        // Never onto a board under the shape itself.
        var owner = to.owner
        while let next = owner {
            if next == id { return }
            owner = h.editor.file.board(containing: next)?.owner
        }
        h.editor.transact { _ = $0.move([id], from: from, to: to) }
    }

    /// Makes a shape one of another kind, which holds shapes where it held none, or the other way about.
    private mutating func turn(_ id: ShapeID) {
        guard let board = h.editor.file.board(containing: id), let box = h.editor.shape(inFile: id)?.box, h.editor.file[BoardID(owner: id)].shapes.isEmpty else { return }
        let way = number(4), caption = one(of: Self.captions)
        h.editor.transact(on: board) { transaction in
            _ = switch way {
            case 0: transaction.turn(id, into: Corral(box))
            case 1: transaction.turn(id, into: Pocket(box))
            case 2: transaction.turn(id, into: Tile(box, label: caption))
            default: transaction.turn(id, into: Chore(box))
            }
        }
    }

    private mutating func rename(_ id: ShapeID) {
        let caption = chance(85) ? one(of: Self.captions + Self.rare) : nil
        update(id) { record in
            if record.kind == Tile.kind {
                var tile = record.typed(as: Tile.self)
                tile?.props.label = caption ?? ""
                if let tile { record = AnyShapeRecord(tile) }
            } else {
                record[Caption.self] = caption
            }
        }
    }

    private mutating func restack(_ id: ShapeID) {
        let isToFront = chance(50)
        guard h.editor.document.shapes.contains(where: { $0.id == id }) else { return }
        h.editor.transact { if isToFront { $0.bringToFront(id) } else { $0.sendToBack(id) } }
    }

    private mutating func mark(_ id: ShapeID) {
        let isFlag = chance(60), estimate = number(10)
        update(id) { record in
            if isFlag {
                record[Flagged.self] = record[Flagged.self] == true ? nil : true
            } else if var chore = record.typed(as: Chore.self) {
                chore.props.estimate = estimate
                record = AnyShapeRecord(chore)
            }
        }
    }

    private mutating func tint(_ id: ShapeID) {
        let tint = chance(60) ? one(of: TintFormulas.colors) : nil
        update(id) { $0[Tint.self] = tint }
    }

    private mutating func nudge(_ id: ShapeID) {
        let point = CGPoint(x: number(2_000), y: number(900))
        guard h.editor.document.shapes.contains(where: { $0.id == id }) else { return }
        h.editor.transact { $0.moveBox(id, to: point) }
    }
}
