import AppKit
import Canvas
import Geometry
import Palette
import Titles

/// A state, at rest: a small round card on the kit's paper, as big as what it says: its name, and under it in grey a line or two of
/// when a thing is in it. Where a thing begins in it, a dot stands at its left with an arrow into it; where it's a way out of nothing
/// (an arrow comes in from another state and none goes on to one), a ring is round it, worked out from the board's arrows
/// (`StateMachine`). One marked is on its mark's paper with its sign before its name; one that's going has its name struck through.
@MainActor
struct StateDefinition {}

extension StateDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<MachineState>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape), diff = shape[DiffProperty.self], cg = context.cg
        let isEnd = StateMachine.isEnd(shape.id, context.shapes)
        if shape.props.start { drawStart(at: frame, isEnd: isEnd, cg) }
        if isEnd { drawRing(round: frame, diff, cg) }
        context.fillWithShadow(StateStyle.path(frame), diff.map { NSColor(DiffStyle.paper($0)) } ?? KitPaper.color)
        if let diff {
            let sign = RowText.line(diff.sign, .sign(diff))
            RowText.draw(sign, at: frame.minX + StateStyle.signedInset / 2 + 1 - sign.width / 2, middle: frame.minY + StateStyle.topInset + StateStyle.nameLine / 2, in: cg)
        }
        guard !context.isEditing else { return }
        let origin = CGPoint(x: frame.minX + StateWords.inset(isSigned: diff != nil), y: frame.minY + StateStyle.topInset)
        if diff == .removed { cg.setAlpha(DiffStyle.removedAlpha) }
        StateWords.of(shape).text.draw(with: CGRect(origin: origin, size: CGSize(width: StateStyle.mostWordsWidth, height: .greatestFiniteMagnitude)),
                                       options: [.usesLineFragmentOrigin])
    }

    /// The dot, and the arrow from it into the card's left side, at its middle.
    private func drawStart(at frame: CGRect, isEnd: Bool, _ cg: CGContext) {
        let y = frame.midY, left = frame.minX - StateStyle.dotReach, tip = frame.minX - StateStyle.arrowGap - (isEnd ? StateStyle.ringGap : 0)
        cg.setFillColor(StateStyle.canvasInk.cgColor)
        cg.setStrokeColor(StateStyle.canvasInk.cgColor)
        cg.fillEllipse(in: CGRect(x: left, y: y - StateStyle.dot / 2, width: StateStyle.dot, height: StateStyle.dot))
        cg.setLineWidth(StateStyle.arrowWidth)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.move(to: CGPoint(x: left + StateStyle.dot, y: y))
        cg.addLine(to: CGPoint(x: tip, y: y))
        cg.move(to: CGPoint(x: tip - StateStyle.arrowHead, y: y - StateStyle.arrowHead * 0.8))
        cg.addLine(to: CGPoint(x: tip, y: y))
        cg.addLine(to: CGPoint(x: tip - StateStyle.arrowHead, y: y + StateStyle.arrowHead * 0.8))
        cg.strokePath()
    }

    private func drawRing(round frame: CGRect, _ diff: Diff?, _ cg: CGContext) {
        cg.setStrokeColor((diff.map(StateStyle.ringInk) ?? StateStyle.canvasInk).cgColor)
        cg.setLineWidth(StateStyle.ringWidth)
        cg.addPath(StateStyle.path(frame, grownBy: StateStyle.ringGap))
        cg.strokePath()
    }

    /// Its paper's edge, or its ring's round an end, so its outline never runs over the ring.
    func indicatorPath(of shape: ShapeRecord<MachineState>, in context: ShapeContext) -> CGPath {
        StateStyle.path(context.frame(of: shape), grownBy: StateMachine.isEnd(shape.id, context) ? StateStyle.ringGap : 0)
    }
}

/// As big as what it says, wherever it's put: nobody sizes one by hand.
extension StateDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<MachineState>, in context: ShapeContext) -> CGSize {
        StateWords.of(shape, waits: context.layoutInput(StateLayout.waits, of: AnyShapeRecord(shape)) == true).cardSize(isSigned: shape[DiffProperty.self] != nil)
    }
}

/// What it's laid out by besides itself, while it's edited.
enum StateLayout {
    /// Its text has a line under its name with nothing on it yet: room for it.
    static let waits = LayoutInputKey<Bool>("state-words-wait")
}

/// The arrows at it go with it: a state deleted takes its ways in and out ("Delete State and 2 Arrows").
extension StateDefinition: TakesBoundShapes {}

/// One an agent writes more into makes room below, as a note does; typing in one pushes nothing.
extension StateDefinition: MakesRoomWhenWritten {}

/// Zoomed out: its paper, and a bar where each line is; its dot and its ring while they're wide enough to see.
extension StateDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<MachineState>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape), diff = shape[DiffProperty.self], cg = context.cg
        let isEnd = StateMachine.isEnd(shape.id, context.shapes)
        if shape.props.start, StateStyle.dot * context.zoom >= StateStyle.skeletonLeastMark { drawStart(at: frame, isEnd: isEnd, cg) }
        if isEnd, StateStyle.ringGap * context.zoom >= StateStyle.skeletonLeastMark { drawRing(round: frame, diff, cg) }
        KitPaper.drawSkeleton(frame, diff, in: context)
        guard KitPaper.skeletonDrawsRows(context) else { return }
        let x = frame.minX + StateWords.inset(isSigned: diff != nil), room = frame.maxX - StateStyle.inset - x
        var bars: [CGRect] = [], y = frame.minY + StateStyle.topInset
        func add(_ text: String, column: CGFloat, line: CGFloat, bar: CGFloat) {
            var left = CGFloat(SkeletonText.columns(of: text, upTo: KitStyle.skeletonMostColumns * 3)) * column
            while left > 0, y + line <= frame.maxY {
                bars.append(CGRect(x: x, y: y + (line - bar) / 2, width: min(left, room), height: bar))
                left -= room
                y += line
            }
        }
        guard room > 0 else { return }
        add(TitleProperty.folded(shape[TitleProperty.self]) ?? StateStyle.label, column: StateStyle.skeletonNameColumn, line: StateStyle.nameLine, bar: KitStyle.skeletonBarHeight)
        add(shape.props.text, column: StateStyle.skeletonWordsColumn, line: StateStyle.wordsLine, bar: StateStyle.skeletonWordsBar)
        context.fillSkeletonText(bars)
    }
}

/// Its name and its words are typed in it, one text: ↩ goes from its name to its words, and ends it from there.
extension StateDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<MachineState>, context: EditContext<MachineState>) -> EditingView {
        let editor = StateEditor(shape, context: context)
        return EditingView(view: editor, firstResponder: editor.textView)
    }

    var editingStepName: String? { StateStyle.editStep }
}
