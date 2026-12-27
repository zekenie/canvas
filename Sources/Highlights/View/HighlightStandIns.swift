import Canvas
import CoreGraphics
import Geometry
import Selection
import Topology

/// What stands, on the board shown, for what is pointed at on another: a reference to it, else the card that holds it. Chosen once for a
/// board, however the view moves: a mark that went from one reference to the next would point at two things.
@MainActor
struct HighlightStandIns {
    private var board: BoardID?
    /// Where a label brings the person on it; nil when they came by themselves.
    private var middle: CGPoint?
    /// By what is pointed at; nil for one with nothing here.
    private var chosen: [HighlightTarget: HighlightTarget?] = [:]

    /// The board shown is about to be looked at around `middle`: what stands for things there is chosen by that.
    mutating func arrive(at middle: CGPoint?, in editor: CanvasEditor) { (board, self.middle, chosen) = (editor.board, middle, [:]) }

    /// What stands for `target`, one of `targets`; nil for one that is on the board shown, or that nothing here stands for.
    mutating func standIn(for target: HighlightTarget, of targets: [HighlightTarget], in editor: CanvasEditor) -> HighlightTarget? {
        guard editor.document[target.shape] == nil else { return nil }
        if board != editor.board { arrive(at: nil, in: editor) }
        if let known = chosen[target] { return known }
        let found = nearest(editor.standIns(for: target), to: targets, in: editor)
        chosen[target] = .some(found)
        return found
    }

    /// After a commit: what still stands for its thing keeps doing so.
    mutating func settle(in editor: CanvasEditor) {
        chosen = chosen.filter { target, standIn in standIn.map { standIn in editor.standIns(for: target).contains { $0.target == standIn } } ?? false }
    }

    /// The best of those near what is pointed at here too, or near where the person is brought or looks; with none near, the nearest.
    private func nearest(_ standIns: [(target: HighlightTarget, rank: Int)], to targets: [HighlightTarget], in editor: CanvasEditor) -> HighlightTarget? {
        guard standIns.count > 1 else { return standIns.first?.target }
        let context = editor.shapeContext, camera = editor.cameraTarget, view = editor.clearView.rect
        let first = targets.lazy.filter { editor.document[$0.shape] != nil }.compactMap { context.geometry(of: $0.shape)?.bounds }.first
        let near = first?.center ?? self.middle, middle = near ?? camera.toWorld(view.center), reach = near == nil ? 0.5 : 1
        func order(_ standIn: (target: HighlightTarget, rank: Int)) -> (isFar: Int, rank: Int, away: CGFloat) {
            guard let bounds = context.geometry(of: standIn.target.shape)?.bounds else { return (2, standIn.rank, .infinity) }
            let way = bounds.center - middle
            let isNear = abs(way.x) * camera.zoom <= view.width * reach && abs(way.y) * camera.zoom <= view.height * reach
            return (isNear ? 0 : 1, isNear ? standIn.rank : 0, hypot(way.x, way.y))
        }
        return standIns.map { (target: $0.target, order: order($0)) }.min { $0.order < $1.order }?.target
    }
}

extension CanvasEditor {
    /// What stands on a board (the one shown) for a target that isn't on it, the best ranked lowest: a reference to the row it is, or that shows
    /// it, one to the shape it is on, one to a row of what is all pointed at, and the card that holds it. One to another row than it is not.
    func standIns(for target: HighlightTarget, on other: BoardID? = nil) -> [(target: HighlightTarget, rank: Int)] {
        let board = other ?? board, all = topology?.standIns(for: target.shape) ?? []
        let references = all.filter { file.board(containing: $0) == board }.compactMap { reference -> (target: HighlightTarget, rank: Int)? in
            if let row = topology?.directPart(of: reference) {
                return target.row == nil ? (HighlightTarget(reference), 2) : row == target.row ? (HighlightTarget(reference), 0) : nil
            }
            guard let row = target.row, shapeContext.geometry(of: reference)?.parts.frame(row) != nil else { return (HighlightTarget(reference), 1) }
            return (HighlightTarget(reference, .row(row)), 0)
        }
        return references + (file.shape(on: board, holding: target.shape).map { [(HighlightTarget($0), 3)] } ?? [])
    }
}
