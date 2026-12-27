import AppKit
import Canvas
import CoreGraphics
import Geometry
import Neighbors
import Selection

/// The way to what is out of the view: a label at its edge for each thing pointed at that is, and, once what they lead to is lit, for each
/// other board that holds some of that. A click on one, or the key, goes there, as one step back.
extension HighlightState {
    public struct Label {
        public enum Goal: Hashable, Sendable {
            /// One of what is pointed at, by its place there.
            case target(Int)
            /// What they lead to on another board.
            case board(BoardID)
        }

        public let goal: Goal
        public let name: String
        /// Where it is, in view points, and which way the thing lies; nil for one on another board.
        public var rect: CGRect { look.rect }
        public var angle: CGFloat? { look.angle }
        fileprivate(set) var look: EdgeLabel
    }

    /// The labels of what is on: what a click is on, the first what the key goes to.
    public var labels: [Label] { on.map(labels(of:)) ?? [] }

    func label(at point: CGPoint) -> Label? { on == nil ? nil : labels.first { $0.rect.contains(point) } }

    /// Whether there is something out of the view to go to.
    public var canGo: Bool { editor.canStepSelection && !labels.isEmpty }

    /// Somewhere there is to go to, and where it lies from here (view points); nil for one on another board.
    private struct Way {
        let goal: Label.Goal
        let rank: Int
        var view: CGRect?
    }

    /// Everywhere there is to go to from here, in the order the key goes round them: from the one after where it last went.
    private func ways(of shown: ShownHighlight) -> [Way] {
        var ways: [Way] = [], boards: Set<BoardID> = [editor.board]
        func add(_ goal: Label.Goal, _ view: CGRect? = nil) { ways.append(Way(goal: goal, rank: shown.rank(of: goal), view: view)) }
        for (index, (target, place)) in zip(shown.highlight.targets, places(of: shown.highlight)).enumerated() {
            guard let board = editor.file.board(containing: target.shape) else { continue }
            // One they haven't been brought to yet is on its own board, whatever stands for it here.
            if board != editor.board, place.isElsewhere || !shown.wasSeen {
                if boards.insert(board).inserted { add(.target(index)) }
            } else if let place = place.drawn, !place.isInView {
                add(.target(index), place.view)
            }
        }
        for group in shown.elsewhere where boards.insert(group.board).inserted { add(.board(group.board)) }
        ways.sort { $0.rank < $1.rank }
        let next = ways.firstIndex { $0.rank > shown.gone } ?? 0
        return Array(ways[next...] + ways[..<next])
    }

    /// The labels of one, once the view is at rest: the first few ways. Those to other boards stand side by side along the bottom, in the order
    /// the key goes round them, as many as there is room for.
    func labels(of shown: ShownHighlight) -> [Label] {
        guard shown === showing.last, editor.camera == editor.cameraTarget, editor.scheduler.now >= shown.arrives else { return [] }
        var occupied = editor.clearView.covered + (editor.pin?.mark.map { [$0.rect] } ?? [])
        var labels = ways(of: shown).prefix(HighlightsStyle.mostLabels).map { way in
            let name = name(of: way.goal, isAway: way.view == nil, in: shown)
            return switch way.goal {
            case .target: Label(goal: way.goal, name: name, look: shown.look.label(name, for: way.view, in: editor, clearOf: &occupied))
            case .board(let board): Label(goal: way.goal, name: name, look: .board(name, lights(on: board, of: shown)))
            }
        }
        let away = labels.indices.filter { labels[$0].angle == nil }
        let row = EdgeLayout.row(away.map { labels[$0].rect.size }, in: editor.clearView.rect, clearOf: occupied)
        for (index, rect) in zip(away, row) { labels[index].look.rect = rect }
        for index in away.dropFirst(row.count).reversed() { labels.remove(at: index) }
        return labels
    }

    /// The colors of what is lit there.
    private func lights(on board: BoardID, of shown: ShownHighlight) -> [NSColor] {
        let ways = shown.elsewhere.first { $0.board == board }?.directions ?? []
        return [.downstream, .upstream].filter(ways.contains).compactMap { editor.reach?.color(of: $0) }
    }

    /// What a label calls it, one on another board with that board's name: a shape, or the first of several with how many more there are.
    private func name(of goal: Label.Goal, isAway: Bool, in shown: ShownHighlight) -> String {
        let file = editor.file
        switch goal {
        case .target(let index):
            let target = shown.highlight.targets[index], name = HighlightWords.name(of: target, in: editor)
            guard isAway, let board = file.board(containing: target.shape) else { return name }
            let more = shown.highlight.targets.count { file.board(containing: $0.shape) == board } - 1
            return editor.withBoard(more > 0 ? "\(name) + \(more)" : name, of: target.shape)
        case .board(let board):
            return shown.elsewhere.first { $0.board == board }.map { editor.neighborNameWithBoard(of: $0.things) } ?? ""
        }
    }

    // MARK: Going there

    /// Goes to the next thing out of the view, or where a label leads, as one step back.
    public func go(to goal: Label.Goal? = nil) {
        guard let on, editor.canStepSelection, let goal = goal ?? labels.first?.goal else { return }
        switch goal {
        case .target(let index):
            guard on.highlight.targets.indices.contains(index), goes(to: on.highlight.targets[index], of: on) else { return }
        case .board(let board):
            guard let group = on.elsewhere.first(where: { $0.board == board }), editor.canShow(board) else { return }
            navigating(from: editor.navigationStart) {
                guard editor.showBoard(board) else { return }
                // The nearest first, with what stands by it for what is pointed at.
                let context = editor.shapeContext, things = group.things.prefix(HighlightsStyle.mostLanded).compactMap { context.geometry(of: $0)?.bounds }
                standIns.arrive(at: things.first?.center, in: editor)
                let marked = places(of: on.highlight).compactMap { $0.drawn?.thing }
                if let camera = landing(on: things.prefix(1) + marked + things.dropFirst(), with: group.things).camera() { editor.camera = camera }
            }
        }
        on.gone = on.rank(of: goal)
        run = nil
        stay()
        tick()
        editor.canvasButtonsDidChange()
    }

    private func goes(to target: HighlightTarget, of on: ShownHighlight) -> Bool {
        guard let board = editor.file.board(containing: target.shape) else { return false }
        let start = editor.navigationStart, seen = on.wasSeen ? on.arrives : nil
        let showsAnother = board != editor.board && (seen == nil || place(of: target, in: on.highlight) == nil)
        if showsAnother, !editor.canShow(board) { return false }
        if seen == nil { on.start(at: editor.scheduler.now, from: showsAnother ? nil : editor.camera) }
        if showsAnother {
            navigating(from: start) {
                guard editor.showBoard(board) else { return }
                if let camera = landing(on.highlight, first: target).camera() { editor.camera = camera }
            }
        } else if let camera = landing(on.highlight, first: target).camera() {
            move(on, to: camera, from: start)
        }
        // Seen already, it is as it was when the view gets there; else it plays as the view arrives.
        if let seen { on.arrives = seen }
        on.wasSeen = true
        return true
    }
}

/// A label at the view's edge as a canvas button.
struct HighlightButton: Hashable, Sendable {
    let goal: HighlightState.Label.Goal
}
