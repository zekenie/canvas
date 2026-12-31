import AppKit
import Canvas
import Connections
import ContextMenus
import Geometry
import Mentions
import Selection
import Topology

extension PluginRegistrar {
    /// The skill's keeper, and what holds of what may be in one, whatever kits are on.
    mutating func skillKeeping() {
        service { SkillKeeper(editor: $0) }
        admission { admission in
            admission.context.service(SkillKeeper.self)?.judge(admission) ?? .admits
        }
        keepsOnDelete(SkillFile.self) { record, transaction in
            guard record.path?.isMain == true, let home = transaction.document[record.id]?.container, transaction.document[home]?.kind == Skill.kind else { return nil }
            return "SKILL.md stays"
        }
        readOnlyShapes(mayBeDeleted: true) { $0.typed(as: Skill.self)?.props.origin != nil }
        dropTarget { editor, ids, pointer in editor.skillKeeper?.dropTarget(for: ids, at: pointer.world) }
        overlay(SkillDragCaption())
        skillFoot()
        skillTokens()
    }

    /// A double-click on empty room in a skill is a new file of it.
    mutating func skillPlacing() {
        placedWithoutTool(SkillFile.self, size: SkillStyle.fileSize) { SkillFile() }
        placementFit { fit in
            guard fit.kindIsOpen, fit.record.kind != SkillFile.kind, case .container(let home) = fit.place,
                  fit.context.document[home]?.kind == Skill.kind else { return nil }
            return AnyShapeRecord(ShapeRecord(id: fit.record.id, SkillFile(frame: fit.frame(of: SkillStyle.fileSize), text: "")))
        }
        // A double-click on a skill makes a file in it, however little room it has: what the canvas would put down there is pushed out of
        // one too small for it before it could be made a file. Registered before the foot's buttons, which come first.
        shapeFaces(at: { editor, shape, _ -> ShapeID? in shape.kind == Skill.kind && !editor.isReadOnly(shape.id) ? shape.id : nil },
                   click: { _, _ in }, doubleClick: { skill, editor in editor.skillKeeper?.newFile(in: skill) })
    }
}

extension SkillKeeper {
    /// Whether a shape stays what it is in a skill: a note, or a reference to one.
    func isNote(_ record: AnyShapeRecord) -> Bool {
        editor.registry.words(of: record) != nil
            || editor.registry.standIns.directTarget(of: record).flatMap(editor.shape(inFile:)).map { editor.registry.isTextCard($0.kind) } == true
    }

    /// Only files and notes come into a skill, and its `SKILL.md` leaves no skill.
    func judge(_ admission: Admission) -> Admission.Verdict {
        func isSkill(_ place: ShapePlace?) -> Bool {
            if case .container(let id) = place { return editor.shape(inFile: id)?.kind == Skill.kind }
            return false
        }
        for arrival in admission.arrivals {
            let file = arrival.record.typed(as: SkillFile.self)
            if !arrival.isNew, file?.path?.isMain == true, isSkill(arrival.from) {
                return .refuses(shaking: Set(admission.arrivals.map(\.record.id)), saying: SkillWords.needsMain)
            }
            if isSkill(arrival.to), file == nil, !isNote(arrival.record) {
                return .refuses(shaking: Set(admission.arrivals.map(\.record.id)), saying: SkillWords.takesOnly)
            }
        }
        return .admits
    }

    /// The front-most skill at a point, of those not being dragged.
    private func skill(at point: CGPoint, besides ids: Set<ShapeID>) -> ShapeID? {
        let document = editor.document
        return skills.ids(in: editor).filter { !ids.contains($0) && document[$0]?.box?.contains(point) == true }
            .max { document.index(of: $0) ?? 0 < document.index(of: $1) ?? 0 }
    }

    /// What a skill won't have, or `SKILL.md` can't leave, said before what's dragged is let go. A note dragged in stays a note.
    func dropTarget(for ids: [ShapeID], at point: CGPoint) -> DropTarget? {
        dragging = nil
        guard !skills.ids(in: editor).isEmpty else { return nil }
        let dragged = Set(ids)
        // The arrows between cards dragged together only go along with them.
        let ids = ids.filter { id in editor.document[id].map { editor.registry.connectionEnds(of: $0) == nil } ?? false }
        let skill = skill(at: point, besides: dragged)
        // Out of its skill: what stays in says so.
        if ids.contains(where: { id in
            guard let record = editor.document[id], record.typed(as: SkillFile.self)?.path?.isMain == true, let home = self.skill(holding: record) else { return false }
            return home != skill
        }) {
            dragging = (SkillWords.needsMain, point)
            return nil
        }
        guard let skill else { return nil }
        let coming = ids.compactMap { editor.document[$0] }.filter { $0.container != skill }
        guard !coming.isEmpty, !editor.isReadOnly(skill) else { return nil }
        // What a skill refuses is let go beside it like any shape, so long as it doesn't lie in it.
        let room = editor.document[skill]?.box ?? .null
        if coming.contains(where: { record in
            guard record.kind != SkillFile.kind, !isNote(record), let box = editor.shapeContext.frame(of: record) else { return false }
            let over = box.intersection(room)
            return !over.isNull && over.width * over.height * 2 >= box.width * box.height
        }) {
            dragging = (SkillWords.takesOnly, point)
            return .refusing(skill, saying: SkillWords.takesOnly)
        }
        return nil
    }
}

/// What a drag into or out of a skill will do, beside the pointer while it lasts.
private struct SkillDragCaption: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        guard let keeper = context.editor.skillKeeper, let words = keeper.saying, let said = keeper.dragging else { return }
        let point = context.editor.camera.toView(said.at)
        CardPiece.caption(words).draw(at: CGPoint(x: (point.x + PromptStyle.pointerGap.width).rounded(), y: (point.y + PromptStyle.pointerGap.height).rounded()))
    }
}
