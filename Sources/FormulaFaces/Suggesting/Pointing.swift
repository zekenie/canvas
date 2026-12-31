import AppKit
import Canvas
import Formulas
import Geometry
import Observation
import Selection
import Topology
import Types

// Pointing: while a formula is written and the caret stands where a name can go, the pointer on a value of the board outlines it and
// says the shortest name that reads it from the shape the formula is for; a click writes it. A second click on a value the formula
// already reads makes that name the one shape's (`{"#1042"}.total`), by its title. By keys the same: ⌥Tab walks the values in view,
// Return writes the one that is on. A press that could write nothing is any press, and ends the field.

/// A value of the board the pointer is on while a name can be written.
struct PointSpot: Hashable, Sendable {
    let cell: FormulaCell
}

/// What has the pointer's hover while a formula is written.
struct WritingSpot: Hashable, Sendable {
    let cell: FormulaCell
}

/// What naming a value goes by of the value itself, read of the board before anything is waited for.
struct PointTarget {
    let cell: FormulaCell
    /// Its row's words, and what a name of it ends in: `color`, `title`, or those words as a formula says them.
    let words: String
    let end: String
    let title: String
    /// Its shape's types and what they are built on; nil where the shape is gone.
    let types: Set<ShapeID>?
}

/// What says which shapes a type's formula reaches from: the file's types, and its edges as written and as read.
typealias PointKin = (types: Set<ShapeID>, literal: TopologySnapshot, resolved: TopologySnapshot)

/// The value pointed at, what a click would write for it, and what that name reads.
struct Pointed: Equatable {
    var cell: FormulaCell
    var name: String
    /// Every value the name reads: the one pointed at, and the others its name stands for.
    var cells: [FormulaCell]
    /// The words of the text the name would take the place of.
    var hole: Range<Int>
    var isByKeys: Bool
}

extension InPlaceWriting {
    // MARK: Where a name can go

    /// The words a name written by pointing would take the place of; nil where the caret stands where none goes.
    func hole(of session: WritingSession) -> Range<Int>? {
        guard session.isFormula, !session.isEnding, !session.isAsking else { return nil }
        return SuggestionReading.hole(in: session.text, caret: session.view.entry.caret, slip: session.problem.flatMap { $0.kind == .slip ? $0.range : nil }, isWords: SuggestionReading.isWords(session.text))
    }

    /// The value of a shape under the pointer that a name can be written for now.
    func pointSpot(on record: AnyShapeRecord, at point: CGPoint) -> PointSpot? {
        guard let session, hole(of: session) != nil else { return nil }
        return pointable(of: record, in: session).first { $0.rect.contains(point) }.map { PointSpot(cell: $0.cell) }
    }

    /// The values of a shape that can be pointed at, and where each stands: all but the one being written; on a type's note its fields, while
    /// a type's formula is written.
    private func pointable(of record: AnyShapeRecord, in session: WritingSession) -> [(cell: FormulaCell, rect: CGRect)] {
        editor.formulaPlaces(of: record).compactMap { place in
            guard place.content == .value || (place.content == .field && session.giver != nil) else { return nil }
            let isWritten = place.slot == session.slot && session.role == .cell && record.id == (place.content == .field ? session.giver : session.shape)
            return isWritten ? nil : (FormulaCell(record.id, place.slot, place.content), place.rect)
        }
    }

    // MARK: The pointer

    /// Watches the value the pointer is on, as the select tool finds it.
    func watchPointer() {
        withObservationTracking {
            _ = editor.hoveredSpot
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                _ = self.editor.scheduler.schedule(after: .zero) { [weak self] in
                    self?.pointerMoved()
                    self?.watchPointer()
                }
            }
        }
    }

    private func pointerMoved() {
        guard let session, !session.isEnding else { return }
        if let spot = editor.hoveredSpot?.id.base as? PointSpot {
            aim(at: spot.cell, byKeys: false, in: session)
        } else if session.pointed?.isByKeys != true {
            clearAim(in: session)
        }
    }

    /// The text or the caret changed: a name that can't be written now is none to point at.
    func updateAim(_ session: WritingSession) {
        if let pointed = session.pointed, hole(of: session) != pointed.hole { clearAim(in: session) }
    }

    func clearAim(in session: WritingSession) {
        session.aiming?.cancel()
        session.aiming = nil
        session.aimingCell = nil
        session.aimWalk = []
        guard session.pointed != nil else { return }
        session.pointed = nil
        holdHover(session)
        editor.setNeedsDisplay()
    }

    /// While a formula is written its light is the only one, so the hover is the field's and no hover lights a shape (`isHoverHeld`): on the value pointed at, where the value is what is
    /// pointed at and no outline stands round the whole of its shape, else on the shape the field is over.
    func holdHover(_ session: WritingSession) {
        let spot = session.isFormula && !session.isEnding ? WritingSpot(cell: session.pointed?.cell ?? session.opening.cell) : nil
        editor.isHoverHeld = spot != nil
        guard spot != nil || editor.heldSpot?.id.base is WritingSpot else { return }
        let held = spot.map { ShapeSpot($0, on: $0.cell.shape) }
        if editor.heldSpot != held { editor.heldSpot = held }
    }

    /// Points at a value: the name for it is worked out by the engine, and outlined once it lands.
    func aim(at cell: FormulaCell, byKeys: Bool, in session: WritingSession) {
        guard let hole = hole(of: session) else { return clearAim(in: session) }
        beginSuggesting(session)
        if let pointed = session.pointed, pointed.cell == cell, pointed.hole == hole { return }
        session.aiming?.cancel()
        session.aimingCell = cell
        let target = target(cell), index = index, takesSeveral = takesSeveral(session)
        session.aiming = waiting(for: session) { [weak session, weak editor] () -> (name: String, cells: [FormulaCell])? in
            guard let session, let index else { return nil }
            return await Self.wouldSay(target, at: hole.lowerBound, in: session, takesSeveral: takesSeveral, index: index) {
                guard let editor, let literal = editor.topology?.snapshot(.literal), let resolved = editor.topology?.snapshot() else { return nil }
                return (editor.types?.types ?? [], literal, resolved)
            }
        } then: { field, session, said in
            guard session.aimingCell == cell else { return }
            session.aimingCell = nil
            guard let said, field.hole(of: session) == hole else { return }
            session.pointed = Pointed(cell: cell, name: said.name, cells: said.cells, hole: hole, isByKeys: byKeys)
            field.holdHover(session)
            field.editor.setNeedsDisplay()
            if byKeys { field.editor.announce("\(said.name), \(field.valueWords(of: cell))") }
        }
    }

    /// What a value says, for VoiceOver: its name and what it comes to.
    private func valueWords(of cell: FormulaCell) -> String {
        guard let record = editor.shape(inFile: cell.shape), let said = book?.said(of: record).first(where: { $0.key == cell.slot }) else { return title(of: cell.shape) }
        return "\(title(of: cell.shape)), \(said.name) \(SaidWords.words(said))"
    }

    // MARK: The press

    /// Whether a press on the board at a point is one that writes a name.
    func claimsPress(at world: CGPoint) -> Bool {
        guard let session, let pointed = session.pointed, !session.isEnding else { return false }
        return editor.formulaPlace(of: pointed.cell)?.contains(world) == true
    }

    func pressed(at world: CGPoint) {
        guard let session, claimsPress(at: world), let pointed = session.pointed else { return }
        writeName(of: pointed, in: session)
    }

    /// Writes the name pointed at where it goes, and the pointer or the keys are on no value until the next place for a name.
    func writeName(of pointed: Pointed, in session: WritingSession) {
        clearAim(in: session)
        mend(pointed.hole, with: pointed.name, in: session)
    }

    // MARK: By keys

    /// ⌥Tab: the next value of the board in view, in reading order; false where no name can go.
    func aimNext(back: Bool, in session: WritingSession) -> Bool {
        guard hole(of: session) != nil else { return false }
        if session.aimWalk.isEmpty {
            let view = editor.unobscuredViewport
            let shapes = view.isEmpty ? [] : editor.paintOrder(in: editor.camera.toWorld(view))
            var cells: [(cell: FormulaCell, rect: CGRect)] = []
            for record in shapes {
                cells += pointable(of: record, in: session)
            }
            session.aimWalk = cells.sorted { ($0.rect.minY.rounded() / 10).rounded(.down) != ($1.rect.minY.rounded() / 10).rounded(.down)
                ? $0.rect.minY < $1.rect.minY : $0.rect.minX < $1.rect.minX }.prefix(Self.mostWalked).map(\.cell)
            session.aimAt = nil
        }
        guard !session.aimWalk.isEmpty else { return false }
        let count = session.aimWalk.count
        let next = session.aimAt.map { ($0 + (back ? -1 : 1) + count) % count } ?? (back ? count - 1 : 0)
        session.aimAt = next
        aim(at: session.aimWalk[next], byKeys: true, in: session)
        return true
    }

    static let mostWalked = 120

    // MARK: What a name would be

    // Working one out waits for the engine again and again, so none of it is the field's (`waiting(for:on:then:)`): it is given what it
    // goes by of the value, and reads the session and what the engine says.

    private func target(_ cell: FormulaCell) -> PointTarget {
        let givers = editor.shape(inFile: cell.shape).map { index?.key(of: $0)?.givers ?? [] }
        let types = givers.map { givers in Set(givers + givers.flatMap { editor.types?.lineage(of: $0) ?? [] }) }
        return PointTarget(cell: cell, words: words(of: cell.slot, on: cell.shape), end: endWord(of: cell), title: title(of: cell.shape), types: types)
    }

    /// The shortest name that reads a value from the shape the formula is for, and every value that name reads; for a type's formula, as one of
    /// its shapes says it. Where one value goes and the name reads several, and where the formula says the name already, the one shape's by
    /// its title. Nil where nothing reads it: a field of a type no relationship leads to, a shape whose title is another's too.
    /// `place` is where in the text the name would go.
    private static func wouldSay(_ value: PointTarget, at place: Int, in session: WritingSession, takesSeveral: Bool, index: FormulaIndex,
                                 kin: @MainActor () -> PointKin?) async -> (name: String, cells: [FormulaCell])? {
        // Each reading is waited for once: one that ended without landing (the field closed) is no reason to look again, which a task already
        // done answers at once, never giving the main actor up.
        var waited: Task<Void, Never>?
        while session.facts == nil, let reading = session.factsTask, reading != waited {
            waited = reading
            await reading.value
        }
        guard let facts = session.facts, !Task.isCancelled else { return nil }
        let target = value.cell, end = value.end
        if target.content == .field { return session.giver.flatMap { path(from: $0, to: target.shape, facts: facts) }.map { (name: $0 + end, cells: [target]) } }
        guard let sample = facts.sample, let types = value.types else { return nil }
        let own = end.hasPrefix("'") ? "me." + end : end.isEmpty ? "me" : end
        /// The value by its shape's title, where no other shape is called so.
        func alone() async -> (name: String, cells: [FormulaCell])? {
            let query = "{" + SuggestionReading.title(value.title) + "}"
            guard !value.title.isEmpty, let told = await index.workings([FormulaAsk(FormulaText("count(\(query))", order: .labelsFirst), on: sample)]),
                  told.first?.working?.reads.first?.items.map(\.shape) == [target.shape] else { return nil }
            return (query + (end.isEmpty ? "" : "." + end), [target])
        }
        if case .name(let spot) = SuggestionReading.spot(in: session.text, caret: session.view.entry.caret), spot.isInner {
            // In a test a name is that of the thing tested: one of those says it plain, and the shape itself after `me`.
            if target.shape == sample { return (own.hasPrefix("me") ? own : "me." + own, [target]) }
            guard spot.tested.count == 1, let told = await index.workings([FormulaAsk(FormulaText("count(\(spot.tested[0].text))", order: .labelsFirst), on: sample)]),
                  let items = told.first?.working?.reads.first?.items.compactMap(\.shape), items.contains(target.shape) else { return await alone() }
            return (FormulaText.saying(value.words, afterDot: true), items.map { FormulaCell($0, target.slot) })
        }
        if target.shape == sample { return (own, [target]) }
        var from = [sample]
        if let giver = session.giver {
            // Every shape of the type says its own value by the plain name.
            if types.contains(giver) { return (own, [target]) }
            guard let kin = kin() else { return nil }
            from += await TypeShapes.near(target.shape, of: giver, types: kin.types, in: kin.literal, readIn: kin.resolved).filter { $0 != sample }
        }
        var found: (path: String, shapes: [ShapeID])?
        for shape in from where found == nil {
            found = await route(from: shape, to: target.shape, facts: facts, index: index)
            if Task.isCancelled { return nil }
        }
        guard let found else { return await alone() }
        let name = found.path + (end.isEmpty ? "" : "." + end)
        // Where a value goes and not a list, a name that reads several is none of it; and one the formula says already is the one shape's.
        // The whole of a formula may be a list where what it fills holds several.
        let call = SuggestionReading.call(in: session.text, around: session.view.entry.caret)
        let isList = call.map(listFunctions.contains) ?? (takesSeveral && String(session.text.prefix(place)).trimmed.isEmpty)
        if found.shapes.count > 1, (session.giver == nil && !isList) || says(name, in: session.text.prefix(place)) { return await alone() }
        return (name, found.shapes.map { FormulaCell($0, target.slot) })
    }

    /// The functions that take a list, where a name that reads several is one thing.
    private static let listFunctions: Set<String> = ["sum", "avg", "min", "max", "count", "any", "all", "first", "last", "unique", "join", "sort", "take"]

    /// What the end of a name is for a value: `color`, `title`, or its row's words.
    private func endWord(of cell: FormulaCell) -> String {
        switch cell.slot {
        case FormulaNames.colorSlot: "color"
        case FormulaNames.titleSlot: "title"
        case "": ""
        default: FormulaText.saying(words(of: cell.slot, on: cell.shape), afterDot: true)
        }
    }

    /// The path of rows that leads from the shapes of a type to those of another, up to the name that ends it (`orders.`); empty for the type
    /// itself, nil where none does.
    private static func path(from type: ShapeID, to far: ShapeID, facts: SuggestionFacts) -> String? {
        if type == far { return "" }
        var seen: Set<ShapeID> = [type], front: [(type: ShapeID, path: String)] = [(type, "")]
        for _ in 0..<routeDepth {
            var next: [(type: ShapeID, path: String)] = []
            for (type, path) in front {
                for row in facts.set(of: FormulaNamesKey([type])).rows {
                    let said = path + FormulaText.saying(row.label, afterDot: !path.isEmpty) + "."
                    for giver in row.keys.flatMap(\.givers) {
                        if giver == far { return said }
                        if seen.insert(giver).inserted { next.append((giver, said)) }
                    }
                }
            }
            front = next
        }
        return nil
    }

    /// The path of lists and rows that leads from a shape to another, as a formula says it: the first that does, trying every name the
    /// shape answers to, then every name of what those lead to, three steps at most.
    private static func route(from me: ShapeID, to target: ShapeID, facts: SuggestionFacts, index: FormulaIndex) async -> (path: String, shapes: [ShapeID])? {
        var seen: Set<ShapeID> = [me], said = Set<String>()
        var front: [(at: ShapeID, path: String)] = [(me, "")]
        for depth in 0..<routeDepth {
            var paths: [String] = []
            for (at, path) in front {
                for word in facts.set(of: at).rows.map(\.label) + FormulaNames.everyShapesLists {
                    let path = path + FormulaText.saying(word, afterDot: !path.isEmpty)
                    if paths.count < routeAsks, said.insert(path).inserted { paths.append(path) }
                }
            }
            var found: [[ShapeID]] = []
            if depth == 0, me == facts.sample {
                found = paths.map(facts.list)
            } else {
                guard let told = await index.workings(paths.map { FormulaAsk(FormulaText("count(\($0))", order: .labelsFirst), on: me) }), !Task.isCancelled else { return nil }
                found = told.map { $0.working?.reads.first?.items.compactMap(\.shape) ?? [] }
            }
            if let at = found.firstIndex(where: { $0.contains(target) }) { return (paths[at], found[at]) }
            var next: [(at: ShapeID, path: String)] = []
            // Of what a path leads to, a few say what names go on from it.
            for (path, shapes) in zip(paths, found) { for shape in shapes.prefix(routeFront) where seen.insert(shape).inserted { next.append((shape, path + ".")) } }
            front = next
        }
        return nil
    }

    nonisolated static let routeDepth = 3
    static let routeAsks = 60
    static let routeFront = 3

    /// Whether a text already reads a name.
    private static func says(_ name: String, in text: Substring) -> Bool {
        var before = String(text).trimmed
        while let last = before.last, "(,+-*/<>=&[ ".contains(last) { before.removeLast() }
        guard let tree = try? FormulaTree(reading: SuggestionReading.closed(before)) else { return false }
        let characters = Array(tree.text), wanted = SuggestionReading.plain(name)
        return tree.references.contains { SuggestionReading.plain(String(characters[$0.range])) == wanted }
    }
}

/// What a value says, as one line: `cost 1480`.
enum SaidWords {
    static func words(_ said: SaidValue) -> String {
        switch said.words {
        case .typed(let text): text
        case .worked(let worked): worked.spoken.map { "= " + $0 } ?? ""
        case .box(let on): on ? "yes" : "no"
        case .draft(let text): FormulaEntry.said(text)
        case .nothing: "–"
        }
    }
}

/// The values pointed at, outlined, and the name a click would write.
struct PointingOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard let pointed = editor.inPlaceWriting?.pointedNow, let rect = editor.formulaPlace(of: pointed.cell) else { return }
        let view = editor.camera.toView(rect)
        let font = NSFont.systemFont(ofSize: WritingStyle.tipFont, weight: .medium)
        let text = NSAttributedString(string: pointed.name, attributes: [.font: font, .foregroundColor: NSColor.white])
        let size = text.size(), tip = CGRect(x: view.minX - 2, y: view.maxY + WritingStyle.tipGap, width: ceil(size.width) + 2 * WritingStyle.tipPadding, height: WritingStyle.tipHeight)
        context.cg.saveGState()
        context.cg.setShadow(offset: CGSize(width: 0, height: -3), blur: 12, color: CGColor(gray: 0, alpha: 0.5))
        WritingStyle.ring.setFill()
        NSBezierPath(roundedRect: tip, xRadius: WritingStyle.tipRadius, yRadius: WritingStyle.tipRadius).fill()
        context.cg.restoreGState()
        text.draw(at: CGPoint(x: tip.minX + WritingStyle.tipPadding, y: tip.midY - size.height / 2))
    }
}

extension InPlaceWriting {
    /// The value pointed at now, if one is.
    var pointedNow: Pointed? { session?.pointed }

    /// The values the name pointed at reads, outlined where they stand: what the core draws.
    var pointedOutlines: Outlines {
        guard let pointed = session?.pointed else { return Outlines() }
        return Outlines(rects: pointed.cells.compactMap { editor.formulaPlace(of: $0) })
    }

    /// The name a click on the value pointed at would write; nil where none is.
    public var pointedName: String? { session?.pointed?.name }

    /// The values the name pointed at reads.
    public var pointedCells: [FormulaCell] { session?.pointed?.cells ?? [] }

    /// Whether a name can be written by pointing now.
    public var canPoint: Bool { session.map { hole(of: $0) != nil } ?? false }

    /// ⌥Tab: points at the next value of the board in view, as the keys do.
    @discardableResult
    public func pointNext(back: Bool = false) -> Bool { session.map { aimNext(back: back, in: $0) } ?? false }

    /// Return on a value pointed at by keys: its name is written. False where none is.
    @discardableResult
    func writePointedName(in session: WritingSession) -> Bool {
        guard let pointed = session.pointed, pointed.isByKeys else { return false }
        writeName(of: pointed, in: session)
        return true
    }
}
