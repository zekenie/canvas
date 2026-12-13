import Canvas
import CanvasRPC
import Colors
import CoreGraphics
import Formulas
import Foundation
import Geometry
import Palette
import Titles
import Topology

// Working a look out: what the answer's formula read, and what that was worked out from, over the engine's workings.

/// A value some formula fills, by the shape and the slot.
private struct Slot: Hashable {
    let shape: ShapeID
    let slot: String
}

@MainActor
extension FormulaLooking {
    /// What the look comes to; nil where there is nothing to light (no answer, the editor gone) or it was dropped.
    func work(_ look: FormulaLook) async -> Landed? {
        guard let index, editorIfOpen != nil else { return nil }
        let resolver = Resolver(editor: editor, index: index)
        let walk = ReachWalk(slot: { resolver.slot($0, $1, $2) }, givesFormula: { resolver.gives($0, $1) })
        if let trial = look.trial { return await workTrial(trial, look, index, walk) }
        return switch look.cell.content {
        case .value: await workValue(look, index, walk)
        case .formula: await workFormula(look, index, walk)
        case .name, .covered, .overs, .new, .field: nil
        }
    }

    /// Whether what came of a wait is still wanted, and the editor there to show it: the window may have closed meanwhile.
    private var isWanted: Bool { !Task.isCancelled && editorIfOpen != nil }

    // MARK: A value

    private func workValue(_ look: FormulaLook, _ index: FormulaIndex, _ walk: ReachWalk) async -> Landed? {
        let cell = look.cell
        guard let answer = index.answer(of: cell.shape, cell.slot) else { return nil }
        if case .problem(let problem) = answer.outcome {
            switch problem.kind {
            case .loop: return await loop(look, problem, index)
            case .waits: return waits(look, problem, index)
            default: break
            }
        }
        guard let formula = index.formula(of: cell.shape, cell.slot, from: answer.source) else { return nil }
        // Where its words are wrong: in those shown, which need not be the ones it is kept in, where they read at all.
        var reaching = Reaching(index: index, walk: walk), working: FormulaWorking?, wrong = answer.problem?.range
        if let tree = try? FormulaTree(reading: formula.text) {
            let told = await index.working(formula, filling: cell.slot, on: cell.shape)
            guard isWanted else { return nil }
            working = told?.working
            if answer.problem != nil { wrong = told?.problem?.range }
            if let working {
                let first = walk.add(ReachWalk.Level(shape: cell.shape, slot: cell.slot, tree: tree, order: formula.order, working: working), only: look.only, to: &reaching.reach)
                await reaching.follow(first)
                guard isWanted else { return nil }
            }
        }
        if working == nil {
            reaching.reach.raise(cell.shape, FormulaReach.Shape(strength: 1))
            reaching.reach.raise(cell, FormulaMark(.answer))
        }
        let reach = reaching.reach, problem = answer.problem, isSlip = problem?.kind == .slip || problem?.kind == .unfinished
        let voice: PillContent.Voice = if let problem, !isSlip { .message(problem.message) } else {
            .formula(formula.text, wrong: isSlip ? wrong : nil)
        }
        let names = Self.names(in: voice), giver: ShapeID? = if case .giver(let giver) = answer.source { giver } else { nil }
        let content = PillContent(voice: voice, names: names.count > 1 ? names : [], alsos: alsos(of: cell, voice, formula.order, reach, index, walk), giver: giver, dots: colorDots(of: cell.slot, in: voice))
        return Landed(look: look, reach: reach, pill: content, said: said(look, voice, reach, working))
    }

    /// The color of each word a formula that gives a color says, which stands a dot of it before it.
    private func colorDots(of slot: String, in voice: PillContent.Voice) -> [Int: Tone] {
        guard slot == ColorBook.formulaSlot, case .formula(let text, _) = voice, let book = editor.colors else { return [:] }
        return Dictionary(book.colorWords(in: text).map { ($0.offset, $0.swatch.solid) }, uniquingKeysWith: { first, _ in first })
    }

    /// The names a formula reads, in the order they are written, each once.
    private static func names(in voice: PillContent.Voice) -> [Range<Int>] {
        guard case .formula(let text, _) = voice else { return [] }
        var names: [Range<Int>] = []
        for piece in FormulaPiece.of(text) {
            if case .reference(let range) = piece.part, !names.contains(range) { names.append(range) }
        }
        return names
    }

    /// Values of the shape's own that the formula reads and that stand nowhere on the board, said after their names.
    private func alsos(of cell: FormulaCell, _ voice: PillContent.Voice, _ order: FormulaText.NameOrder, _ reach: FormulaReach, _ index: FormulaIndex,
                       _ walk: ReachWalk) -> [Range<Int>: String] {
        guard case .formula(let text, _) = voice, let record = editor.shape(inFile: cell.shape) else { return [:] }
        var said: [Range<Int>: String] = [:]
        for piece in FormulaPiece.of(text) {
            guard case .reference(let range) = piece.part, let slot = walk.slot(cell.shape, piece.text, order) else { continue }
            let own = FormulaCell(cell.shape, slot)
            guard reach.cells[own]?.part == .read, editor.formulaPlace(of: own) == nil else { continue }
            if let value = index.value(in: slot, on: record), !value.isBlank { said[range] = value.shown(today: index.today(), title: title(of:)) }
        }
        return said
    }

    // MARK: A formula being written

    /// What a formula that is being written reads on the shape it is tried on, as resting on its answer would light it, and what that read
    /// itself. Where it reads nothing (it doesn't read yet, or it is a number) nothing is lit but the answer's place; emptied, the answers
    /// it leaves are faint.
    private func workTrial(_ trial: FormulaTrial, _ look: FormulaLook, _ index: FormulaIndex, _ walk: ReachWalk) async -> Landed? {
        var reaching = Reaching(index: index, walk: walk)
        let cell = trial.cell, slot: String? = cell.slot.isEmpty ? nil : cell.slot
        if let formula = trial.formula, let tree = try? FormulaTree(reading: formula.text) {
            let told = await index.working(formula, filling: slot, on: cell.shape)
            guard isWanted else { return nil }
            if let working = told?.working {
                let first = walk.add(ReachWalk.Level(shape: cell.shape, slot: slot, tree: tree, order: formula.order, working: working), only: trial.only, to: &reaching.reach)
                await reaching.follow(first)
                guard isWanted else { return nil }
            }
            // What reads nothing lights nothing: the board is not dimmed for the answer alone.
            if reaching.reach.cells.values.allSatisfy({ $0.part == .answer }), reaching.reach.arrows.isEmpty { reaching.reach = FormulaReach() }
            if let giver = trial.giver, !reaching.reach.shapes.isEmpty { reaching.reach.raise(giver, FormulaReach.Shape(strength: 1)) }
        }
        for cell in trial.faint { reaching.reach.raise(cell, FormulaMark(.faint)) }
        return Landed(look: look, reach: reaching.reach, pill: nil, said: "")
    }

    // MARK: Trouble

    /// A loop: its shapes, the arrows their formulas read each other by, and the values that loop, red.
    private func loop(_ look: FormulaLook, _ problem: FormulaProblem, _ index: FormulaIndex) async -> Landed? {
        var reach = FormulaReach()
        let ring = Set(problem.shapes).union([look.cell.shape])
        var asks: [Reaching.Ask] = []
        for id in ring {
            reach.shapes[id] = FormulaReach.Shape(strength: 1)
            for (slot, answer) in index.answers(of: id) where answer.problem?.kind == .loop {
                reach.cells[FormulaCell(id, slot)] = FormulaMark(.trouble)
                asks.append(Reaching.Ask(shape: id, slot: slot, strength: 1, source: answer.source))
            }
        }
        // Not every arrow between them is the loop's: one nothing reads by is none of it, and taking it away would mend nothing.
        let read = await Reaching.arrows(readBy: Array(asks.prefix(FacesStyle.deeperWorkings)), in: index)
        guard isWanted else { return nil }
        let arrows = Set(connections(among: ring)).intersection(read)
        for arrow in arrows { reach.arrows[arrow] = FormulaReach.Arrow(strength: 1, isLoop: true) }
        // The arrow that closes it: the one drawn last.
        let closing = editor.document.shapes.last { arrows.contains($0.id) }?.id
        return Landed(look: look, reach: reach, pill: PillContent(voice: .message(problem.message), closing: closing), said: problem.message)
    }

    /// What an answer waits for: the shape with the trouble and the arrow there.
    private func waits(_ look: FormulaLook, _ problem: FormulaProblem, _ index: FormulaIndex) -> Landed? {
        var reach = FormulaReach()
        let me = look.cell.shape
        reach.raise(me, FormulaReach.Shape(strength: 1))
        reach.raise(look.cell, FormulaMark(.answer))
        if let waited = problem.shapes.first {
            reach.raise(waited, FormulaReach.Shape(strength: 1))
            for (slot, answer) in index.answers(of: waited) where answer.problem.map({ $0.kind != .waits }) ?? false {
                reach.cells[FormulaCell(waited, slot)] = FormulaMark(.trouble)
            }
            for arrow in connections(among: [me, waited]) { reach.arrows[arrow] = FormulaReach.Arrow(strength: 1) }
        }
        return Landed(look: look, reach: reach, pill: PillContent(voice: .message(problem.message)), said: problem.message)
    }

    /// The arrows that join shapes of a set to each other.
    private func connections(among shapes: Set<ShapeID>) -> [ShapeID] {
        guard let topology = editor.topology else { return [] }
        var found = Set<ShapeID>()
        for shape in shapes {
            for edge in topology.edges(of: shape, .outgoing) where edge.isConnection && shapes.contains(edge.target) { found.insert(edge.carrier) }
        }
        return Array(found)
    }

    // MARK: A type's formula

    /// A giver's formula rested on: the type's note and every shape it fills, with what each read itself.
    private func workFormula(_ look: FormulaLook, _ index: FormulaIndex, _ walk: ReachWalk) async -> Landed? {
        let giver = look.cell.shape, slot = look.cell.slot
        var reaching = Reaching(index: index, walk: walk)
        reaching.reach.raise(giver, FormulaReach.Shape(strength: 1))
        let filled = index.shapes(filledBy: giver, slot), chosen = firstWorked(of: filled)
        let asks = chosen.map { Reaching.Ask(shape: $0, slot: slot, strength: 1, source: .giver(giver)) }
        await reaching.work(asks, depth: 0, isNear: true)
        guard isWanted else { return nil }
        let formula = index.names(for: FormulaNamesKey([giver]))?.values.first { $0.key == slot }?.formula
        return Landed(look: look, reach: reaching.reach, pill: nil, said: formula.map { "\($0.text), \(chosen.count == 1 ? "1 shape" : "\(filled.count) shapes")" } ?? "")
    }

    /// The shapes of a giver's formula that are worked out, as many as a look works out: those in view first, then the rest of this board, then
    /// those on other boards, each in a fixed order, the others not put in order unless they are come to.
    private func firstWorked(of filled: Set<ShapeID>) -> [ShapeID] {
        let view = editor.viewportSize
        let inView = view.width > 0 && view.height > 0 ? Set(editor.paintOrder(in: editor.camera.toWorld(CGRect(origin: .zero, size: view))).map(\.id)) : []
        var places: [[ShapeID]] = [[], [], []]
        for id in filled { places[inView.contains(id) ? 0 : editor.document[id] != nil ? 1 : 2].append(id) }
        var chosen: [ShapeID] = []
        for place in places where chosen.count < FacesStyle.deeperWorkings {
            chosen += place.sorted { $0.rawValue < $1.rawValue }.prefix(FacesStyle.deeperWorkings - chosen.count)
        }
        return chosen
    }

    // MARK: What is said

    /// What VoiceOver says of an answer that has the keyboard, after what its part is called, which says the value: the formula and how
    /// much it read, or, with one name of it asked about alone, the name and what that came to; or why there is no answer.
    private func said(_ look: FormulaLook, _ voice: PillContent.Voice, _ reach: FormulaReach, _ working: FormulaWorking?) -> String {
        guard case .formula(let text, _) = voice else { return voice.words }
        guard let only = look.only, let working, let index, let tree = try? FormulaTree(reading: text) else { return "\(text), read \(reach.readCount) \(reach.readCount == 1 ? "value" : "values")" }
        let characters = Array(text), came = working.inPlace(of: tree, today: index.today(), title: title(of:))
        return ([String(characters[only.clamped(to: characters.indices)])] + came.filter { $0.reference == only }.map(\.text)).joined(separator: ": ")
    }

    private func title(of id: ShapeID) -> String? { editor.shape(inFile: id).flatMap { editor.registry.title(of: $0) } }
}

/// What a name in a formula stands for on a shape, and whether a formula fills a slot: asked of the file as it is, each shape once.
@MainActor
private final class Resolver {
    private weak var editor: CanvasEditor?
    private let index: FormulaIndex
    private var sources: [ShapeID: [String: FormulaSource]] = [:]
    private var names: [FormulaNamesKey: FormulaNames?] = [:]
    /// Which value the givers define a name is on every shape of theirs.
    private var defined: [Defined: String?] = [:]

    private struct Defined: Hashable {
        let key: FormulaNamesKey
        let name: String
        let order: FormulaText.NameOrder
    }

    init(editor: CanvasEditor, index: FormulaIndex) {
        self.editor = editor
        self.index = index
    }

    func slot(_ shape: ShapeID, _ name: String, _ order: FormulaText.NameOrder) -> String? {
        guard let record = editor?.shape(inFile: shape) else { return nil }
        let names = index.key(of: record).flatMap { self.names(for: $0) }
        if let key = index.key(of: record), let slot = definedSlot(name, order, for: key) { return slot }
        // What each shape has of its own comes before the words all of them have.
        return ReachNames.slot(of: name, in: names, typedKeys: index.typedKeys(of: record) + Array(sources(of: shape).keys), order: order)
    }

    private func names(for key: FormulaNamesKey) -> FormulaNames? {
        if let kept = names[key] { return kept }
        let made = index.names(for: key)
        names[key] = made
        return made
    }

    private func definedSlot(_ name: String, _ order: FormulaText.NameOrder, for key: FormulaNamesKey) -> String? {
        let asked = Defined(key: key, name: name, order: order)
        if let kept = defined[asked] { return kept }
        let slot = ReachNames.slot(of: name, in: names(for: key), order: order).flatMap { $0.hasPrefix("$") ? nil : $0 }
        defined[asked] = slot
        return slot
    }

    func gives(_ shape: ShapeID, _ slot: String) -> Bool { sources(of: shape)[slot] != nil }

    /// The slots formulas fill on a shape, and whose they are.
    private func sources(of shape: ShapeID) -> [String: FormulaSource] {
        if let kept = sources[shape] { return kept }
        let made = index.sources(of: shape)
        sources[shape] = made
        return made
    }
}

/// The levels of one look worked out, a level at a time: every working of a level asked for at once.
@MainActor
private struct Reaching {
    struct Ask: Hashable {
        let shape: ShapeID
        let slot: String
        let strength: CGFloat
        let source: FormulaSource?

        func hash(into hasher: inout Hasher) {
            hasher.combine(shape)
            hasher.combine(slot)
        }

        static func == (a: Ask, b: Ask) -> Bool { a.shape == b.shape && a.slot == b.slot }
    }

    let index: FormulaIndex
    let walk: ReachWalk
    var reach = FormulaReach()
    private var used = 0
    private var done = Set<Slot>()

    init(index: FormulaIndex, walk: ReachWalk) {
        self.index = index
        self.walk = walk
    }

    /// What was read that is worked out from something: at most `FacesStyle.deeperWorkings` of it, the strongest of each level first.
    mutating func follow(_ first: [ReachWalk.Deeper]) async {
        var frontier = first, depth = 1
        while !frontier.isEmpty, used < FacesStyle.deeperWorkings, !Task.isCancelled {
            var best: [Slot: ReachWalk.Deeper] = [:]
            for next in frontier where !done.contains(Slot(shape: next.shape, slot: next.slot)) {
                let key = Slot(shape: next.shape, slot: next.slot)
                if (best[key]?.strength ?? -1) < next.strength { best[key] = next }
            }
            let ordered = best.values.sorted { a, b in
                if a.strength != b.strength { return a.strength > b.strength }
                return a.shape == b.shape ? a.slot < b.slot : a.shape.rawValue < b.shape.rawValue
            }
            let asks = ordered.prefix(FacesStyle.deeperWorkings - used).map { Ask(shape: $0.shape, slot: $0.slot, strength: $0.strength, source: nil) }
            frontier = await work(Array(asks), depth: depth)
            depth += 1
        }
    }

    /// Works each ask out, all at once, and lights what each read; what was worked out from something is what comes back.
    @discardableResult
    mutating func work(_ asks: [Ask], depth: Int, isNear: Bool = false) async -> [ReachWalk.Deeper] {
        used += asks.count
        for ask in asks { done.insert(Slot(shape: ask.shape, slot: ask.slot)) }
        let evaluations = await Self.workings(of: asks, in: index)
        var next: [ReachWalk.Deeper] = []
        for (offset, evaluated) in evaluations.enumerated() {
            guard let (formula, evaluation) = evaluated, let working = evaluation.working, let tree = try? FormulaTree(reading: formula.text) else { continue }
            let ask = asks[offset]
            next += walk.add(ReachWalk.Level(shape: ask.shape, slot: nil, tree: tree, order: formula.order, working: working, strength: ask.strength, depth: depth),
                             isNear: isNear, to: &reach)
        }
        return next
    }

    /// The arrows each ask's formula went over to what it read.
    static func arrows(readBy asks: [Ask], in index: FormulaIndex) async -> Set<ShapeID> {
        Set(await workings(of: asks, in: index).flatMap { $0?.1.working?.reads.flatMap { $0.arrows + $0.items.compactMap(\.via) + $0.without.compactMap(\.via) } ?? [] })
    }

    /// What one ask's formula came to.
    private struct Worked: Sendable {
        let formula: FormulaText
        let evaluation: FormulaEvaluation
    }

    /// Every ask's formula and what it came to, in the order of the asks, all asked at once.
    private static func workings(of asks: [Ask], in index: FormulaIndex) async -> [(FormulaText, FormulaEvaluation)?] {
        let tasks = asks.map { ask in
            Task { @MainActor () -> Worked? in
                guard let formula = index.formula(of: ask.shape, ask.slot, from: ask.source),
                      let evaluation = await index.working(formula, filling: ask.slot, on: ask.shape) else { return nil }
                return Worked(formula: formula, evaluation: evaluation)
            }
        }
        return await withTaskCancellationHandler {
            var all: [(FormulaText, FormulaEvaluation)?] = []
            for task in tasks {
                let worked = await task.value
                all.append(worked.map { ($0.formula, $0.evaluation) })
            }
            return all
        } onCancel: {
            for task in tasks { task.cancel() }
        }
    }
}
