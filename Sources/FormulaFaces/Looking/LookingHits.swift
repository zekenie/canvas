import Canvas
import CoreGraphics
import Formulas
import Geometry
import Selection
import Types

/// What the pointer can be on that this module draws: the pill and its names, the loop's pill, and the counts at the window's edge.
enum FacesButton: Hashable, Sendable {
    /// The pill, off any name: pressed, it opens the formula.
    case pill
    /// One name of the formula in the pill: asked about alone while the pointer is on it; pressed, it opens the formula.
    case name(Range<Int>)
    /// The pill of a loop an arrow closes: pressed, it selects the arrow.
    case loop
    /// The count of what was read past an edge of the window: pressed, it brings what was read into view.
    case far(FarSide)
}

/// The rest of the shape whose answer the pointer lit: the pointer is on what the light is about, and not on the shape for whoever
/// lights that as a whole (a hover's reach), so one light holds there and no other comes over it.
struct LitShape: Hashable, Sendable {}

@MainActor
extension FormulaLooking {
    // MARK: Spots

    /// The value of a formula that the pointer is on, of those a shape shows: a value a formula gives, or a giver's own formula.
    func spot(on record: AnyShapeRecord, at point: CGPoint) -> FormulaCell? {
        guard let index else { return nil }
        var sources: [String: FormulaSource]?
        for place in editor.formulaPlaces(of: record) where place.rect.contains(point) {
            switch place.content {
            case .formula:
                return FormulaCell(record.id, place.slot, .formula)
            case .value:
                if sources == nil { sources = index.sources(of: record.id) }
                if sources?[place.slot] != nil { return FormulaCell(record.id, place.slot) }
            case .name, .covered, .overs, .new, .field: continue
            }
        }
        return nil
    }

    /// Whether the pointer on a shape is on the one its light is about, off its values.
    func isLit(_ record: AnyShapeRecord) -> Bool { look?.origin == .pointer && landed?.look.cell.shape == record.id && look?.cell.shape == record.id }

    // MARK: Buttons

    func button(atViewPoint point: CGPoint) -> FacesButton? {
        guard landed != nil else { return nil }
        for button in farButtons where button.rect.contains(point) { return .far(button.side) }
        guard let pill else { return nil }
        let world = editor.camera.toWorld(point), rect = pill.placement.rect
        guard rect.contains(world) else { return nil }
        if pill.content.closing != nil { return .loop }
        let local = CGPoint(x: (world.x - rect.minX) / pill.placement.unit, y: (world.y - rect.minY) / pill.placement.unit)
        for name in pill.layout.names where pill.content.names.contains(name.range) {
            if name.rects.contains(where: { $0.insetBy(dx: -FacesStyle.nameReach, dy: 0).contains(local) }) { return .name(name.range) }
        }
        return .pill
    }

    /// A press on the pill opens the formula it says, over its words: the shape's own or its type's.
    private func openFormula() {
        guard let cell = look?.cell else { return }
        _ = openPill(of: cell)
    }

    /// Opens the formula the pill of an answer says, over its words where the pill stands.
    func openPill(of cell: FormulaCell, closed: @escaping @MainActor (FormulaOpeningClose) -> Void = { _ in }) -> Bool {
        var words: CGRect?
        if let pill, look?.cell == cell {
            let placement = pill.placement
            var rect = placement.rect
            rect.origin.x += FacesStyle.pillPaddingLeading * placement.unit
            rect.size.width -= (FacesStyle.pillPaddingLeading + FacesStyle.pillPaddingTrailing) * placement.unit
            words = rect
        }
        // A formula a locked type gives is not changed from where it is said: the type shakes.
        if let index, case .giver(let giver)? = index.answer(of: cell.shape, cell.slot)?.source, editor.isReadOnly(inFile: giver) {
            editor.refuseChanges(to: [giver])
            return false
        }
        // The pill's part stands as it was while its formula is written over it, so the keyboard has somewhere to come back to.
        heldPill = pillPlace(on: cell.shape)
        let isOpen = light?.open(FormulaOpening(cell, part: .formula, over: words, closed: { [weak self] close in
            closed(close)
            // The answer is looked at again, and the pill stands as it is then.
            self?.lookAgainSoon()
        })) ?? false
        if !isOpen { heldPill = nil }
        return isOpen
    }

    /// What the pill of an answer says, before it has been worked out and drawn: the formula, or why there is no answer. Nil where
    /// the answer has no formula to open: none, or a loop, whose Return selects the arrow that closes it.
    func pillWords(of cell: FormulaCell) -> String? {
        guard cell.content == .value, !editor.drawsSkeletons, let index, let answer = index.answer(of: cell.shape, cell.slot) else { return nil }
        if let problem = answer.problem, problem.kind == .loop { return nil }
        guard let formula = index.formula(of: cell.shape, cell.slot, from: answer.source) else { return nil }
        if let problem = answer.problem, problem.kind != .slip, problem.kind != .unfinished { return problem.message }
        return formula.text
    }

    /// What VoiceOver calls the pill stop before the name of the value it says the formula of.
    static let formulaOf = "Formula of "

    /// What a value is called, as its row says it; a property's slot by its caption.
    func name(of cell: FormulaCell) -> String {
        if let property = index?.caption(of: cell.slot, on: editor.shape(inFile: cell.shape)) { return property }
        let field = editor.shape(inFile: cell.shape).flatMap { record in editor.fieldBook?.all(of: record).first { $0.field.name == cell.slot } }
        return field.map { FieldName.words(of: $0.field) } ?? FieldName.words(ofKey: cell.slot)
    }

    /// The pill of the answer the keys are on in a shape, as it has stood since the answer was lit.
    func pillPlace(on shape: ShapeID) -> FormulaPillPlace? {
        let held = heldPill?.answer.shape == shape ? heldPill : nil
        guard let look, look.origin == .keys, look.cell.shape == shape, landed?.look.cell == look.cell, let pill, pill.content.closing == nil,
              let words = pillWords(of: look.cell), held == nil || light?.writing == nil else { return held }
        heldPill = nil
        return FormulaPillPlace(answer: look.cell, rect: pill.placement.rect, title: "\(Self.formulaOf)\(name(of: look.cell)), \(words)")
    }

    func click(_ button: FacesButton) {
        switch button {
        case .loop:
            selectClosingArrow()
        case .far:
            bringIntoView()
        case .pill, .name:
            openFormula()
        }
    }
}
