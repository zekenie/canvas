import AppKit
import Canvas
import ContextMenus
import Geometry
import DetailPanel
import Keyboard
import LanguageModels
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A prompt, as a card: the talk so far and what's being written, or its other side, what's sent.
@MainActor
struct PromptCardDefinition {}

extension PromptCardDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<PromptCard>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape), metrics = PromptMetrics(shape, in: context.shapes), cg = context.cg
        CardPaper.drawFolded(frame, corner: ThreadStyle.corner, flap: ThreadStyle.flap, in: context)
        func at(_ corner: CGPoint) -> CGPoint { CGPoint(x: frame.minX + corner.x, y: frame.minY + corner.y) }
        if let back = metrics.back { return back.pieces.forEach { $1.draw(at: at($0)) } }
        let state = context.shapes.service(PromptState.self), typed = context.isEditing ? state?.typing(in: shape.id) : nil
        // Of a long talk only what's in view is drawn.
        let view = cg.boundingBoxOfClipPath.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let turns = metrics.thread.turns.filter { $0.y < view.maxY && $0.y + $0.turn.height > view.minY }
        let folds = metrics.thread.folds.filter { $0.rect.minY < view.maxY && $0.rect.maxY > view.minY }
        // The bands reach the card's edges, so the paper's own cuts them.
        cg.saveGState()
        cg.addPath(PromptStyle.path(frame, corner: ThreadStyle.corner))
        cg.clip()
        ThreadStyle.band.setFill()
        for band in turns.map(\.band) + folds.map(\.rect) { band.offsetBy(dx: frame.minX, dy: frame.minY).fill(using: .sourceOver) }
        if let lit = state?.lit(on: shape.id), let placed = metrics.thread[lit] {
            PromptStyle.litFill.setFill()
            CGRect(x: frame.minX, y: frame.minY + placed.y, width: frame.width, height: placed.turn.height).fill(using: .sourceOver)
        }
        cg.restoreGState()
        if let header = metrics.thread.header { header.piece.draw(at: at(header.rect.origin)) }
        for fold in folds { fold.piece.draw(at: at(fold.rect.origin)) }
        for placed in turns {
            let turn = placed.turn, id = turn.source.turn
            // The one being typed in draws its words and their tints in its editor.
            if typed != .you(id) {
                context.dimmed(placed.isAfter) { draw(turn.text, turn.blanks.map(placed.moved), turn.style, names: turn.source.names, in: placed.moved(turn.words), at: frame.origin, context) }
            }
            context.dimmed(placed.isAfter || placed.isAskedAnew) {
                for (corner, piece) in turn.pieces { piece.draw(at: at(CGPoint(x: corner.x, y: corner.y + placed.y))) }
            }
        }
        if typed != .box {
            if shape.props.text.isBlank {
                PromptFront.placeholder(asked: !shape.props.turns.isEmpty).draw(with: metrics.words.offsetBy(dx: frame.minX, dy: frame.minY), options: .usesLineFragmentOrigin)
            } else {
                draw(metrics.text, metrics.blanks, metrics.style, names: metrics.names, in: metrics.words, at: frame.origin, context)
            }
        }
        for (corner, piece) in PromptFront.pieces(shape, metrics, in: context.shapes) { piece.draw(at: at(corner)) }
    }

    private func draw(_ text: MentionText, _ blanks: [CGRect], _ style: MentionTextStyle, names: [String]?, in rect: CGRect, at corner: CGPoint, _ context: RenderContext) {
        PromptStyle.blankFill.setFill()
        for blank in blanks {
            let tint = blank.insetBy(dx: 0, dy: PromptStyle.blankInset).offsetBy(dx: corner.x, dy: corner.y + PromptStyle.blankDrop)
            NSBezierPath(roundedRect: tint, xRadius: PromptStyle.blankRadius, yRadius: PromptStyle.blankRadius).fill()
        }
        context.drawMentionText(placement(of: text, style, in: rect, at: corner, names: names))
    }

    /// `names` are what its pills say: those the words were measured by.
    private func placement(of text: MentionText, _ style: MentionTextStyle, in rect: CGRect, at corner: CGPoint, names: [String]?) -> MentionTextPlacement {
        MentionTextPlacement(text, in: rect.offsetBy(dx: corner.x, dy: corner.y), style: style, lines: Int(rect.height / PromptStyle.lineHeight), names: names)
    }

    /// Where its words are drawn, for what reads them off the card: their pills, Find and VoiceOver.
    func words(of shape: ShapeRecord<PromptCard>, in context: ShapeContext) -> [MentionTextPlacement] {
        let metrics = PromptMetrics(shape, in: context), corner = context.frame(of: shape).origin
        guard metrics.back == nil else { return [] }
        return metrics.thread.turns.map { placement(of: $0.turn.text, $0.turn.style, in: $0.moved($0.turn.words), at: corner, names: $0.turn.source.names) }
            + [placement(of: metrics.text, metrics.style, in: metrics.words, at: corner, names: metrics.names)]
    }

    func geometry(of shape: ShapeRecord<PromptCard>, in context: ShapeContext) -> ShapeGeometry {
        let frame = context.frame(of: shape)
        let metrics = PromptMetrics(shape, in: context)
        // An arrow to the card comes in level at a fixed place under its top, whatever its foot does; one out of an answer leaves level with it.
        let met = CGRect(x: frame.minX, y: frame.minY + min(ThreadStyle.arrowDepth, frame.height / 2), width: frame.width, height: 0)
        var parts = metrics.thread.answers(of: shape.props).map { turn, rect, isShown in
            // On the back they're none of what shows, and are where the card's middle is.
            PartFrame(id: turn, rect: metrics.back == nil ? rect : CGRect(x: 0, y: metrics.height / 2, width: metrics.width, height: 0), isShown: isShown && metrics.back == nil)
        }
        if metrics.back == nil { parts += metrics.rows.map { PartFrame(id: $0.row.id, rect: $0.rect, isConnectable: false) } }
        for at in parts.indices { parts[at].rect = parts[at].rect.offsetBy(dx: frame.minX, dy: frame.minY) }
        // Each skill's arrow has a place of its own, in the order they stand, so no two cross.
        var from: [ShapeID: [ShapeEntry]] = [:]
        for (place, end) in (context.service(PromptState.self)?.arrivals(of: shape.id) ?? []).enumerated() {
            let depth = min(ThreadStyle.arrowDepth + CGFloat(place) * PromptStyle.arrowStep, max(frame.height / 2, frame.height - ThreadStyle.arrowFoot))
            from[end] = ShapeEntry.sides(of: CGRect(x: frame.minX, y: frame.minY + depth, width: frame.width, height: 0))
        }
        return ShapeGeometry(outline: frame.polygon, bounds: frame, parts: PartFrames(parts.sorted { $0.rect.minY < $1.rect.minY }), entries: ShapeEntry.sides(of: met),
                             isMetLevel: true, entriesFrom: from)
    }

    func indicatorPath(of shape: ShapeRecord<PromptCard>, in context: ShapeContext) -> CGPath { PromptStyle.path(context.frame(of: shape), corner: ThreadStyle.corner) }
}

extension RenderContext {
    /// Draws quieter, where that's how it is.
    @MainActor fileprivate func dimmed(_ isDim: Bool, _ draw: () -> Void) {
        guard isDim else { return draw() }
        cg.saveGState()
        cg.setAlpha(ThreadStyle.dimAlpha)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }
}

extension PromptCardDefinition: PromptKitCard {
    func laidOutSize(of shape: ShapeRecord<PromptCard>, in context: ShapeContext) -> CGSize {
        CGSize(width: shape.frame.width, height: PromptMetrics(shape, in: context).height)
    }
}

extension PromptCardDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<PromptCard>, in context: RenderContext) { CardPaper.drawSkeleton(context.shapes.frame(of: shape), in: context) }
}

extension PromptCardDefinition: Editable {
    var editingStepName: String? { "Typing" }

    /// A locked card's answers are read where they are, their words selected and copied.
    func opensToRead(_ shape: ShapeRecord<PromptCard>, at point: CGPoint?, in context: ShapeContext) -> Bool {
        guard let state = context.service(PromptState.self), case .claude(let turn) = state.placeToOpen(shape, at: point) else { return false }
        return state.answer(of: turn, on: shape.id) != nil
    }

    /// The box of the words typed in, with the room a tint takes either side of them: the rows stay where they are, to be pressed. An answer's are
    /// typed in on the whole card.
    func editingFrame(of shape: ShapeRecord<PromptCard>, in context: ShapeContext) -> CGRect? {
        let frame = context.frame(of: shape), metrics = PromptMetrics(shape, in: context)
        guard metrics.back == nil, let place = context.service(PromptState.self)?.typing(in: shape.id), let words = metrics.words(of: place.turn) else { return frame }
        return words.offsetBy(dx: frame.minX, dy: frame.minY).insetBy(dx: -PromptStyle.nameRoom, dy: 0)
    }

    func makeEditingView(for shape: ShapeRecord<PromptCard>, context: EditContext<PromptCard>) -> EditingView {
        guard let state = context.service(PromptState.self) else { return typing(shape, context, at: nil) }
        // The words are the front's.
        context.service(PromptBoard.self)?.look(at: shape.id) { $0.isTurned = false }
        switch state.placeToOpen(shape, at: context.startPoint) {
        case .claude(let turn): return answering(turn, of: shape, context, state) ?? typing(shape, context, at: nil)
        case .you(let turn): return typing(shape, context, at: turn)
        case .box: return typing(shape, context, at: nil)
        }
    }

    private func typing(_ shape: ShapeRecord<PromptCard>, _ context: EditContext<PromptCard>, at turn: PartID?) -> EditingView {
        context.service(PromptState.self)?.type(in: shape.id, at: turn)
        let editor = PromptEditor(prompt: shape, context: context, turn: turn)
        return EditingView(view: editor, firstResponder: editor.textView)
    }

    /// Nil where the turn has no words of an answer.
    private func answering(_ turn: PartID, of shape: ShapeRecord<PromptCard>, _ context: EditContext<PromptCard>, _ state: PromptState) -> EditingView? {
        let id = shape.id
        guard let picks = context.service(PromptPicks.self), let run = state.answer(of: turn, on: id)?.run else { return nil }
        let surface = CardAnswerSurface(AnswerPlace(prompt: id, turn: turn, run: run), context, in: state, of: picks.editor) { [weak picks] in picks?.run(id) }
        let editor = AnswerEditor(surface, in: state)
        return EditingView(view: editor, firstResponder: editor.first ?? editor)
    }
}

/// A press on the words being written on a card, and where.
private struct WordsFace: Hashable, Sendable {
    let prompt: ShapeID
    let point: CGPoint
}

@MainActor
enum PromptCardStyle {
    static let label = "Prompt"
    static let symbol = "text.bubble"
    /// First in its pill, as the design has it: what's here is run.
    static let pillSymbol = "play.fill"
    static let size = CGSize(width: 360, height: PromptStyle.padding * 2 + PromptStyle.lineHeight)
    static let minimumWidth: CGFloat = 200
}

extension PluginRegistrar {
    /// The kind: its look, its name, its panel and the Prompt tool.
    mutating func promptCards() {
        service { PromptPicks(editor: $0) }
        service { PromptState(editor: $0) }
        service { PromptRoom(editor: $0) }
        layoutInput(PromptSettings.key) { record, reading in
            guard let prompt = record.typed(as: PromptCard.self) else { return nil }
            return PromptSettings(prompt.props, catalog: reading.service(PromptState.self)?.catalog ?? .shipped)
        }
        shape(PromptCardDefinition()) { prompt in
            prompt.label(PromptCardStyle.label, systemImage: PromptCardStyle.symbol)
            prompt.tool(label: PromptCardStyle.label, systemImage: PromptCardStyle.symbol, shortcut: "m",
                        placing: prompt.editingPlacement(size: PromptCardStyle.size) { PromptCard() })
            prompt.placementFit { placed, fit in
                guard let picks = fit.context.service(PromptPicks.self), placed.props.models.isEmpty, !picks.lastModels.isEmpty || !picks.lastEffort.isEmpty else { return nil }
                var placed = placed
                placed.props.models = picks.lastModels
                placed.props.effort = picks.lastEffort
                return placed
            }
            prompt.madeBeside { made, neighbor in
                guard var prompt = made.typed(as: PromptCard.self), let other = neighbor.typed(as: PromptCard.self) else { return made }
                prompt.props.models = other.props.models
                prompt.props.effort = other.props.effort
                prompt.props.picks = other.props.picks
                prompt.frame.size.width = other.frame.width
                return AnyShapeRecord(prompt)
            }
            prompt.accessibility { prompt, editor in
                let standing = editor.promptBoard?.standing(of: prompt.id) ?? .notRun, count = prompt.props.turns.count
                let turned = editor.service(PromptState.self).flatMap { state in
                    editor.promptBoard?.look(of: prompt.id).isTurned == true ? state.front(of: prompt.id).map { PromptSent.spoken($0.request, method: state.method) } : nil
                }
                guard count > 0 else { return AccessibleTraits(value: turned ?? prompt.props.text.said(prompt.props.text.pillNames(editor.mentions))) }
                let skills = editor.skills(triedBy: prompt.id).map(editor.skillName)
                return AccessibleTraits(labelParts: ["\(count) turn\(count == 1 ? "" : "s")"], value: turned,
                                        states: [standing.rawValue] + (skills.isEmpty ? [] : [JoinedSkill.said(skills)]))
            }
            prompt.tint(PromptStyle.tint)
            prompt.title(symbolInPill: true, placeholderInPill: PromptCardStyle.label, coverSurface: PromptStyle.paper)
            prompt.titlePillLook { _, _ in TitlePillLook(symbol: PromptCardStyle.pillSymbol) }
            prompt.mentionable()
            prompt.mentionText { PromptCardDefinition().words(of: $0, in: $1) }
            prompt.mentionLayout(naming: .headline) { $0.props.everyPill }
            prompt.resizable(minimumSize: CGSize(width: PromptCardStyle.minimumWidth, height: PromptStyle.lineHeight))
            prompt.contentsRow { prompt, _ in
                ContentsLabel(prompt.props.opening.text.firstLine ?? "", placeholder: PromptCardStyle.label, systemImage: PromptCardStyle.symbol)
            }
            prompt.details(header: { $prompt in TitleHeader($prompt, placeholder: PromptCardStyle.label, systemImage: PromptCardStyle.symbol) }) {
                DetailSection(in: PromptTab.self, id: "prompt.rows") { $prompt in
                    PromptPanel(id: $prompt.shapeID, prompt: prompt, picks: $prompt.service(PromptPicks.self))
                }
                .enabledWhileReadOnly()
            }
            prompt.contextMenu { MenuItem(command: .runPrompts) }
        }
        promptBesideKey()
        cardPresses(on: PromptCard.self, named: "buttons") { editor, shape in
            let shapes = editor.shapeContext, corner = shapes.frame(of: shape).origin, metrics = PromptMetrics(shape, in: shapes)
            let pieces = metrics.back?.pieces ?? (metrics.thread.header.map { [($0.rect.origin, $0.piece)] } ?? []) + metrics.thread.folds.map { ($0.rect.origin, $0.piece) }
                + metrics.thread.turns.flatMap { placed in placed.turn.pieces.map { (CGPoint(x: $0.x, y: $0.y + placed.y), $1) } } + PromptFront.pieces(shape, metrics, in: shapes)
            return pieces.flatMap { offset, piece in piece.presses(at: CGPoint(x: corner.x + offset.x, y: corner.y + offset.y)) }
        }
        // The words being written answer the first click as a row does, the ask box and the reply box alike, on a card that isn't selected too: the
        // caret goes where it was pressed, and what's typed next is words.
        shapeFaces(at: { editor, record, point -> WordsFace? in
            guard let shape = record.typed(as: PromptCard.self), !editor.isReadOnly(shape.id) else { return nil }
            let shapes = editor.shapeContext, corner = shapes.frame(of: shape).origin, metrics = PromptMetrics(shape, in: shapes)
            // The reply box has its margins about its words.
            let (over, under) = shape.props.turns.isEmpty ? (0, 0) : (ThreadStyle.boxRule.under, ThreadStyle.boxGap)
            let box = CGRect(x: 0, y: metrics.words.minY - over, width: metrics.width, height: metrics.words.height + over + under)
            return metrics.back == nil && box.offsetBy(dx: corner.x, dy: corner.y).contains(point) ? WordsFace(prompt: shape.id, point: point) : nil
        }, click: { face, editor in
            editor.beginEditing(face.prompt, at: face.point)
        })
        // On its button, to light the turn it would run from.
        shapeSpots { editor, record, point -> RunSpot? in
            guard let shape = record.typed(as: PromptCard.self) else { return nil }
            let shapes = editor.shapeContext, corner = shapes.frame(of: shape).origin, metrics = PromptMetrics(shape, in: shapes)
            let isOn = PromptFront.pieces(shape, metrics, in: shapes).contains { offset, piece in
                piece.presses(at: CGPoint(x: corner.x + offset.x, y: corner.y + offset.y)).contains { AnyHashable($0.id) == AnyHashable("run") && $0.rect.contains(point) }
            }
            return isOn ? RunSpot() : nil
        }
    }
}
