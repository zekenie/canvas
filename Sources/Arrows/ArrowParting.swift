import Adornments
import Canvas
import Connections
import CoreGraphics
import Geometry
import Mentions

// A row's connections to different places (one endpoint's writes to orders and reads from payments: Connections'
// `ConnectionBundle.parting`, LineRows' answer) keep their pills with their row (UX walk 4 evolve-1, walk 3 evolve-5). A pill
// slid to the row by a fan at its far end is stacked out from the row in the row's own band, past the pills before it in the
// stack (`parted`'s order), on a straight stub of its line that turns after it, its end moved along the row's side so each
// line leaves on its own; a pill laid along its line (halfway) moves out along it until clear of the others' lines (walk 3
// connect-4). Both read only the other connections' records and answers (their pills' faces, their ends), never their
// geometry, so no arrow's layout waits on another's label: pure functions of what the index records as read.

/// Where a parted connection leaves its row and, when its pill is slid to that row, where the pill stacks: the end it is at, the
/// end's move along the row's side, and the pill's middle out from the row with the straight stub it sits on (world units; nil
/// for a pill not slid there).
struct PartingStack: Equatable {
    let end: ConnectionBundle.End
    let shift: CGFloat
    /// How many steps `shift` counts from the first of its row's lines to the last (the places among them, less one).
    let steps: CGFloat
    let along: CGFloat?
    let stub: CGFloat
    /// The pill's height, kept inside the row as the end moves (0 for none at the row).
    var keep: CGFloat = 0
}

extension ArrowDefinition {
    /// An arrow's geometry with its detail as its bundle answer (`bundle`), look and end line say, and its parted pill's stack:
    /// the body a frame draws, before its label is laid.
    func laidOut(_ shape: ShapeRecord<Arrow>, bundle: ConnectionBundle?, in context: ShapeContext)
        -> (geometry: ArrowGeometry, detail: ArrowDetail?, line: EndLine?, stack: PartingStack?) {
        // An end of a relationship type is half of a line through its pill, with no head at it and no words (`EndLine`).
        let line = endLine(of: shape, in: context)
        // How its connection's meaning says it looks (its ends' marks, its width), asked here, kept, never per frame.
        let look = look(of: shape, in: context)
        var spread = Self.spread(of: bundle, for: shape.props)
        let stack = line == nil ? bundle.flatMap { Self.partingStack(of: shape, bundle: $0, in: context) } : nil
        if let stack {
            var parted = spread ?? ArrowSpread()
            if stack.end == .start {
                (parted.startShift, parted.startSteps, parted.startStub, parted.startKeep) = (stack.shift, stack.steps, stack.stub, stack.keep)
            } else {
                (parted.endShift, parted.endSteps, parted.endStub, parted.endKeep) = (stack.shift, stack.steps, stack.stub, stack.keep)
            }
            spread = parted
        }
        // Those that come in beside it turn where it does, past the farthest of their pills, which is of a row with several.
        if line == nil, let bundle, !bundle.abreast.isEmpty {
            let nest = CGFloat(bundle.nest) * ArrowStyle.rowLoopStep
            let stub = bundle.abreast.compactMap { id -> CGFloat? in
                if id == shape.id { return stack?.stub }
                guard let record = context.shape(id), let answer = context.layoutInput(ConnectionBundle.input, of: record),
                      (answer.parting?.count ?? 0) > 1 || answer.sharing.count > 1, let other = record.typed(as: Arrow.self) else { return nil }
                return Self.partingStack(of: other, bundle: answer, in: context)?.stub
            }.reduce(0, max) + nest
            var landed = spread ?? ArrowSpread()
            if bundle.landings[.end] != nil { (landed.startStub, landed.startNest) = (stub, nest) } else { (landed.endStub, landed.endNest) = (stub, nest) }
            spread = landed
        }
        // A loop between two rows of one shape: both its stubs run out past what it goes round and its own pill, and its end comes
        // in among the unmarked ends at its row, with no pill there to keep clear of.
        if line == nil, let bundle, let loop = bundle.loop {
            var looped = spread ?? ArrowSpread(), known: [ShapeID: CGFloat] = [:]
            let stub = Self.loopStub(of: shape, bundle: bundle, known: &known, in: context)
            (looped.startStub, looped.endStub) = (stub, stub)
            if let arriving = loop.arriving { (looped.endShift, looped.endSteps) = (CGFloat(arriving.index) - CGFloat(arriving.count - 1) / 2, CGFloat(arriving.count - 1)) }
            spread = looped
        }
        let detail: ArrowDetail? = line == nil && look == nil && bundle == nil ? nil
            : ArrowDetail(line: line, look: look, width: look?.lineWidth ?? ArrowStyle.strokeWidth, spread: spread, bundle: bundle)
        let geometry = arrowGeometry(shape.props, detail: detail, in: context)
        // Its stub as drawn: a database's edge or a narrow gap may have cut it short of where its pill was stacked, which then stands
        // as far out as the stub goes rather than on the turn (review U12-C6): the room past the pill goes first, all but a mark's
        // clearance, then the pill moves in, so two stacked at a row near a reference's pill don't lie on each other.
        var stacked = stack
        if let stack, let along = stack.along {
            let drawn = stack.end == .start ? geometry.stubLengths.start : geometry.stubLengths.end
            if drawn > 0, drawn < stack.stub {
                stacked = PartingStack(end: stack.end, shift: stack.shift, steps: stack.steps, along: max(0, along - max(0, stack.stub - drawn - (ArrowStyle.labelClearance - ArrowStyle.levelMarkClearance))), stub: drawn, keep: stack.keep)
            }
        }
        return (geometry, detail, line, stacked)
    }

    /// How far straight out a loop between two rows of one shape runs before it turns: the larger of its leg, the room its own label
    /// needs (whether or not the person moved it), its own stack's stub, and, for each connection it goes round, that loop's stub and a
    /// step, or the stub of a pill slid to this shape's row. `known` holds how far out each of those worked out puts what goes round
    /// it, so each is worked out once a loop laid out, however they nest; only records and answers are read, never another arrow's geometry.
    static func loopStub(of shape: ShapeRecord<Arrow>, bundle: ConnectionBundle, known: inout [ShapeID: CGFloat], in context: ShapeContext) -> CGFloat {
        let width = labelWidth(of: shape, in: context)
        var stub = max(ArrowStyle.rowLoopLeg, width > 0 ? 2 * ArrowStyle.labelClearance + width : 0, partingStack(of: shape, bundle: bundle, in: context)?.stub ?? 0)
        for id in bundle.loop?.around ?? [] {
            if let out = known[id] {
                stub = max(stub, out)
                continue
            }
            guard let record = context.shape(id), let other = record.typed(as: Arrow.self),
                  let answer = context.layoutInput(ConnectionBundle.input, of: record) else { continue }
            let out = answer.loop != nil ? loopStub(of: other, bundle: answer, known: &known, in: context) + ArrowStyle.rowLoopStep
                : slidToward(answer, of: other.props) != nil ? partingStack(of: other, bundle: answer, in: context)?.stub ?? 0 : 0
            known[id] = out
            stub = max(stub, out)
        }
        return stub
    }

    /// How wide an arrow's label is at most, world units, 0 for one with none.
    static func labelWidth(of arrow: ShapeRecord<Arrow>, in context: ShapeContext) -> CGFloat { labelSize(of: arrow, in: context).width }

    /// How large an arrow's label is at most, world units: its pill's widest face and the padding round it, and its words; zero for
    /// one with neither. Read from its record and Adornments' answer, as `ArrowLabels.laid` sizes it unsqueezed.
    static func labelSize(of arrow: ShapeRecord<Arrow>, in context: ShapeContext) -> CGSize {
        let face = context.layoutInput(AdornmentLead.faces, of: arrow)?.sizes.first
        let words = arrow.props.hasText ? ArrowLabels.size(of: arrow.props.text, bodyBounds: .null, names: context.mentionNames(of: arrow.id)) : nil
        let padding = ArrowStyle.labelPadding
        // As `ArrowLabels.laid` totals it: the padding, the face, and the words with their own padding either side (review U12-C5).
        guard let face else { return words ?? .zero }
        return CGSize(width: padding + face.width + (words?.width ?? padding), height: max(words?.height ?? 0, face.height + 2 * padding))
    }

    /// Where the label of one of several connections with the same two ends goes, along its line: halfway, where the lines run level
    /// enough for their labels to lie one under the other as they do; where they run steeply they are nearer than two labels are
    /// wide, so each label is further along than the last by what takes it clear. Nil for halfway, and where the person placed it.
    /// Read from the others' records and faces, as a stack's pills are, never from their geometry.
    static func slotLabelPosition(of shape: ShapeRecord<Arrow>, bundle: ConnectionBundle, on geometry: ArrowGeometry, in context: ShapeContext) -> CGFloat? {
        guard bundle.slots > 1, shape.props.labelPosition == ArrowLabelLayout.defaultPosition else { return nil }
        let sizes = bundle.sharing.compactMap { context.shape($0)?.typed(as: Arrow.self).map { labelSize(of: $0, in: context) } }.filter { $0.width > 0 }
        let body = geometry.body, length = body.length
        guard sizes.count > 1, length > 0 else { return nil }
        let size = sizes.reduce(CGSize.zero) { CGSize(width: max($0.width, $1.width), height: max($0.height, $1.height)) }
        // From one to the next as they are, halfway, and the way along the line there.
        let apart = geometry.bendAxis * ArrowStyle.slotSpacing, along = (body.point(at: 0.55) - body.point(at: 0.45)).normalized
        guard abs(apart.x) < size.width, abs(apart.y) < size.height else { return nil }
        // The way along that takes them further apart up and down as the line slants (across, the other way), by where its ends are,
        // the same for all of them.
        let chord = geometry.endHandle - geometry.startHandle, way: CGFloat = chord.x * chord.y >= 0 ? 1 : -1
        func step(_ size: CGFloat, apart: CGFloat, along: CGFloat, _ way: CGFloat) -> CGFloat {
            abs(along) < 0.05 ? .infinity : way * (size - apart * way * (along < 0 ? -1 : 1)) / abs(along)
        }
        let down = step(size.height, apart: apart.y, along: along.y, way), across = step(size.width, apart: apart.x, along: along.x, -way)
        return ArrowLabelLayout.defaultPosition + CGFloat(bundle.slotOffset) * (abs(down) <= abs(across) ? down : across) / length
    }

    /// Where a connection parting from a row with others (`ConnectionBundle.parting`) leaves it: moved along the row's side by
    /// where its far end is among theirs, top to bottom, (`shift`, steps from the middle one, `partingLineSpacing` a step or as many as the row's band holds), so each line leaves on its own; a marked end
    /// has no parting, it has a place of its own among the row's marked ends (`ConnectionBundle.fans`). Its pill, slid to the row, stacks
    /// past the pills of those before it in the stack whose pills are slid there too, on a straight stub of its line that turns
    /// after it, so it stays level with its row. A pill slid to its row alone there (no parting: one row's only relation in a fan
    /// into one table, or a closed header's bundle lead) is a stack of one, on the same stub (`loneStack`). Nil for any other.
    static func partingStack(of shape: ShapeRecord<Arrow>, bundle: ConnectionBundle, in context: ShapeContext) -> PartingStack? {
        guard let parting = bundle.parting, parting.count > 1 else { return loneStack(of: shape, bundle: bundle, in: context) }
        let shift = CGFloat(parting.index) - CGFloat(parting.count - 1) / 2
        let steps = CGFloat(parting.count - 1)
        let own = labelWidth(of: shape, in: context)
        guard own > 0, slidToward(bundle, of: shape.props) == parting.end else { return PartingStack(end: parting.end, shift: shift, steps: steps, along: nil, stub: 0) }
        // The pills of those before it in the stack that are slid to the row too.
        let before = pillsBefore(shape, in: bundle.parted, context) { other, answer in
            answer.parted == bundle.parted && slidToward(answer, of: other) == parting.end
        }
        let along = ArrowStyle.labelClearance + before + own / 2
        // Its pill stays inside the row as its line moves (its neighbors' pills are in theirs).
        let keep = context.layoutInput(AdornmentLead.faces, of: shape)?.sizes.first?.height ?? 0
        return PartingStack(end: parting.end, shift: shift, steps: steps, along: along, stub: along + own / 2 + ArrowStyle.labelClearance, keep: keep)
    }

    /// How far out the pills of those before `shape` in `stack` take, those `slidHere` (a bundle's member has none).
    private static func pillsBefore(_ shape: ShapeRecord<Arrow>, in stack: [ShapeID], _ context: ShapeContext,
                                    slidHere: (Arrow, ConnectionBundle) -> Bool) -> CGFloat {
        var before: CGFloat = 0
        for id in stack {
            if id == shape.id { break }
            guard let record = context.shape(id), let other = record.typed(as: Arrow.self),
                  let answer = context.layoutInput(ConnectionBundle.input, of: record), answer.lead == nil, slidHere(other.props, answer) else { continue }
            let width = labelWidth(of: other, in: context)
            if width > 0 { before += width + ArrowStyle.partingLabelGap }
        }
        return before
    }

    /// A pill slid to its row by a fan at its far end, with no other connection parting from that row: a stack of one, its line
    /// straight past it before it turns (UX walk 5 evolve-1: on a curve that had already turned toward a table far above or below, a
    /// row's only pill sat a whole row off, beside a row without that relation). One of several on its path (an endpoint that reads
    /// and writes one table) stacks past the pills of those before it there. Only at a row its shape lists, with a label.
    static func loneStack(of shape: ShapeRecord<Arrow>, bundle: ConnectionBundle, in context: ShapeContext) -> PartingStack? {
        guard let end = slidToward(bundle, of: shape.props) else { return nil }
        guard let binding = shape.props[end == .start ? ArrowEnd.start : .end].binding, let part = binding.part,
              context.geometry(of: binding.shapeID)?.parts.frame(part) != nil else { return nil }
        let own = labelWidth(of: shape, in: context)
        guard own > 0 else { return nil }
        let before = pillsBefore(shape, in: bundle.sharing, context) { other, answer in
            slidToward(answer, of: other).map { other[$0 == .start ? ArrowEnd.start : .end].binding?.part == part } ?? false
        }
        let along = ArrowStyle.labelClearance + before + own / 2
        return PartingStack(end: end, shift: 0, steps: 0, along: along, stub: along + own / 2 + ArrowStyle.labelClearance)
    }

    /// A label laid along its line (`laid`, at `position`) moved out along it, away from the row it parts from with others, until no
    /// other parted line comes within `partingLineClearance` of it; nil where it needs no move, is no parted one, or the person
    /// placed it. Never past the far end's clearance (the label's range).
    func clearOfParted(_ laid: ArrowLabels.Laid, of shape: ShapeRecord<Arrow>, bundle: ConnectionBundle, on geometry: ArrowGeometry,
                       from position: CGFloat?, in context: ShapeContext) -> (position: CGFloat, laid: ArrowLabels.Laid)? {
        guard let parting = bundle.parting, bundle.parted.count > 1, position != nil || shape.props.labelPosition == ArrowLabelLayout.defaultPosition else { return nil }
        let length = geometry.bodyLength
        guard length > 0 else { return nil }
        var others: [ArrowGeometry] = []
        // Those with the same two ends bow apart by their slots, their labels with them.
        let slots = bundle.slots > 1 ? bundle.sharing : []
        for id in bundle.parted where id != shape.id && !slots.contains(id) {
            guard let record = context.shape(id), let other = record.typed(as: Arrow.self) else { continue }
            let answer = context.layoutInput(ConnectionBundle.input, of: record)
            if answer?.lead != nil { continue }
            // Only those parting beside it: a line further off in the row's order is kept from its pill by those between.
            if let theirs = answer?.parting, answer?.parted == bundle.parted, abs(theirs.index - parting.index) > ArrowStyle.partingNeighbors { continue }
            others.append(laidOut(other, bundle: answer, in: context).geometry)
        }
        func clear(_ frame: CGRect, by margin: CGFloat = ArrowStyle.partingLineClearance) -> Bool {
            let grown = frame.insetBy(dx: -margin, dy: -margin)
            return !others.contains { $0.bodyPath.boundingBoxOfPath.intersects(grown) && $0.crosses(grown.polygon) }
        }
        let here = laid.lead ?? laid.frame
        guard !clear(here) else { return nil }
        let step = max(ArrowStyle.partingLabelNudge, length / CGFloat(ArrowStyle.partingLabelSteps)) / length * (parting.end == .start ? 1 : -1)
        // From where it is laid (a position its range held in, near an end, is where the range put it).
        var at = geometry.body.fraction(nearest: CGPoint(x: laid.frame.midX, y: laid.frame.midY))
        var least: (position: CGFloat, laid: ArrowLabels.Laid)?
        while (step > 0 ? at < 1 : at > 0) {
            at += step
            guard let moved = ArrowLabels.laid(of: shape, on: geometry, in: context, position: at) else { break }
            // Held by its range at the far end: as far as it goes.
            if moved == laid { break }
            let shown = moved.lead ?? moved.frame
            if clear(shown) { return (at, moved) }
            // Lines running nearly side by side leave no place with the full room: the first with the least.
            if least == nil, clear(shown, by: ArrowStyle.partingLineLeastClearance) { least = (at, moved) }
        }
        return least
    }
}
