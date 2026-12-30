import AppKit
import Canvas
import Colors
import Connections
import Geometry
import Palette
import Selection

// An arrow is drawn for the distance it is seen from. Close up it is exact. Zoomed out (`editor.drawsSkeletons`), where the rows and
// cards the arrows in a container point at can't be made out, the container is *closed*: an end inside it ends at its border, the
// arrows that then join the same two things are one line, as wide as they are many, and what goes on inside it isn't drawn, or, where
// it is big on screen all the same, is one line for each two of its cards. Twelve arrows between two frames whose rows are a point
// tall say less, each on its own, than that one line does.
//
// - Only on a board with a crowd of arrows (`ArrowStyle.closedCrowd`): on any other each is itself at every zoom, so six databases of ten
//   tables look as they did.
// - An arrow between two whole shapes that both show is drawn as ever, crowd or not. One bound to a closed container itself is one of the
//   lines there: straight, thin and dark among them, it would stand out as if it mattered most.
// - A container that is most of what is seen is never closed, so one database that is all there is to see looks as it did.
// - A marked arrow (`editor.isMarked`: selected, hovered, lit, edited, handled) is drawn as ever, over the lines.
// - A line stands for its arrows as a bundle's lead does for its members: it is hovered, clicked and heard as one (`ShapeMerging`).
// - How many arrows lead out of the view decides how those are thinned, close up and far away alike (`ArrowCrowd`).
//
// tldraw draws every arrow in full at every zoom.
//
// What is kept, and when it is worked out again: what each arrow joins and what each shape is in, shape by shape (`ArrowJoins`), read
// again for the shapes a commit names; which containers are closed, as the zoom changes; what each arrow goes between and the lines
// that makes, all of them when what is closed changes, and otherwise for the arrows a commit gave another end or another place, or whose
// ends it put in another container; how a line runs (`ArrowLineLayout`), all of them as the zoom changes, and otherwise for those whose
// boxes, or what they share a side with, changed. A pan works out only the crowd, from what is in view.

/// A line that stands for the arrows between two things (`ArrowLevels`), as it is drawn.
@MainActor
private final class ArrowLine {
    /// What most of its arrows leave, and what they arrive at.
    let from: ShapeID
    let to: ShapeID
    /// The arrows it stands for, back to front.
    let arrows: [ShapeID]
    /// Whether some of them have a head at either.
    let isHeadedAtStart: Bool
    let isHeadedAtEnd: Bool
    let order: ArrowLineOrder
    /// The containers both its ends are in, the outermost first.
    let within: [ShapeID]

    var way = ArrowLineWay.unlaid
    /// It in stretches, by the container it runs over; nil until it is drawn.
    var stretches: [Stretch]?
    var color: Color?
    /// How it fades, where it leads out of the view.
    var fade: ArrowFade?
    /// Whether its arrows have another line now, or none.
    var isGone = false

    /// Whether some of it can be seen in the view.
    var isShown: Bool { fade?.isGone != true }

    /// A piece of a line over one container, or over none.
    struct Stretch {
        let over: ShapeID?
        /// Whether that container holds neither of the line's ends: it passes behind it, and is drawn faint.
        let isBehind: Bool
        let path: CGPath
        let heads: [[CGPoint]]
    }
    struct Color {
        let isDark: Bool
        /// Nil for arrows with no color of their own.
        let own: CGColor?
    }

    init(from: ShapeID, to: ShapeID, arrows: [ShapeID], first: StackingKey, isHeadedAtStart: Bool, isHeadedAtEnd: Bool, within: [ShapeID]) {
        (self.from, self.to, self.arrows, self.within) = (from, to, arrows, within)
        (self.isHeadedAtStart, self.isHeadedAtEnd) = (isHeadedAtStart, isHeadedAtEnd)
        order = ArrowLineOrder(count: arrows.count, first: first)
    }
}

@MainActor
final class ArrowLevels {
    private unowned let editor: CanvasEditor

    /// Which containers are closed, and which of them are big enough on screen for their cards to be told apart.
    private struct Closed: Equatable {
        var all: Set<ShapeID> = []
        var roomy: Set<ShapeID> = []
    }
    /// What an answer was worked out for.
    private struct Seen: Equatable {
        var changes: Int
        var view: CGRect
        var zoom: CGFloat
        var isFar: Bool
    }

    private var joins = ArrowJoins()
    private var isIndexed = false
    /// The shapes to read again before the index is asked: close up it isn't, however much goes by.
    private var stale: Set<ShapeID> = []
    /// Moves on with whatever an answer may depend on beside the camera.
    private var changes = 0
    private var seen: Seen?

    private var closed = Closed()
    /// What each arrow at a closed container, or in a roomy one, goes between, as it is bound; and the arrows between each two things.
    private var courses: [ShapeID: ArrowPair] = [:]
    private var bunches: [ArrowPair: Set<ShapeID>] = [:]
    /// The lines, one for each two things whose arrows are drawn as one; and all of them, the thinnest first.
    private var lines: [ArrowPair: ArrowLine] = [:]
    private var ordered: [ArrowLine] = []
    private var layout = ArrowLineLayout(zoom: 1)
    /// How many lines run in a container and in none in it, nil for the board.
    private var running: [ShapeID?: Int] = [:]
    /// The arrows not drawn as themselves: a line stands for each, or nothing does.
    private var leftOut: Set<ShapeID> = []

    private var crowd = ArrowCrowd.none
    /// How the arrows that lead out of the view fade, and what is too faint to see anywhere.
    private var fades: [ShapeID: ArrowFade] = [:]
    private var gone: Set<ShapeID> = []
    /// The lines in view by the container each stretch runs over, for the frame being drawn.
    private var painted: [ShapeID?: [(line: ArrowLine, stretch: ArrowLine.Stretch)]]?

    #if DEBUG
    /// How many arrows have been grouped and lines laid (debug builds), for tests that hold what a commit costs.
    fileprivate(set) var arrowsGrouped = 0
    fileprivate(set) var linesLaid = 0
    #endif

    init(editor: CanvasEditor) { self.editor = editor }

    /// How the board's arrows are merged with the camera where it is; nil while each is drawn as itself, in full.
    static func merging(in editor: CanvasEditor) -> (any ShapeMerging)? {
        guard let levels = editor.service(ArrowLevels.self) else { return nil }
        levels.update()
        return levels.leftOut.isEmpty && levels.crowd.thinning == 0 ? nil : levels
    }

    /// How an arrow drawn as itself fades in the frame being drawn; nil for one drawn in full, as a marked one is.
    func fade(of id: ShapeID) -> ArrowFade? {
        guard let fade = fades[id], !editor.isMarked(id) else { return nil }
        return fade
    }

    // MARK: Following the board

    /// Brings everything up to date with the board, the camera and the view: nothing where none has changed.
    private func update() {
        let camera = editor.camera, size = editor.viewportSize
        let now = Seen(changes: changes, view: camera.toWorld(CGRect(origin: .zero, size: size)), zoom: camera.zoom, isFar: editor.drawsSkeletons)
        guard now != seen, size.width > 0, size.height > 0 else { return }
        seen = now
        painted = nil
        // A board where nothing is in a container has none to close.
        if now.isFar, editor.document.namesContainers { merge(in: size) } else if !closed.all.isEmpty { merge(Closed()) }
        thin(to: now.view)
    }

    private func merge(in size: CGSize) {
        let news = read(), now = whatIsClosed(in: size), zoom = editor.camera.zoom
        guard let news, now == closed else { return merge(now) }
        var pairs = group(news.arrows)
        if zoom == layout.zoom {
            for shape in news.shapes { pairs.formUnion(layout.lines(at: shape)) }
        } else {
            layout = ArrowLineLayout(zoom: zoom)
            pairs.formUnion(lines.keys)
        }
        lay(pairs)
        if !news.ground.isEmpty {
            for line in ordered where news.ground.contains(where: line.way.bounds.touches) { line.stretches = nil }
        }
    }

    /// Makes every line again, for what is closed now.
    private func merge(_ now: Closed) {
        (closed, courses, bunches, lines, ordered, running, leftOut) = (now, [:], [:], [:], [], [:], [])
        layout = ArrowLineLayout(zoom: editor.camera.zoom)
        guard !closed.all.isEmpty else { return }
        lay(group(joins.all.keys))
    }

    /// Reads what has changed since the index was last asked, and says what may be otherwise for it: nil for all of it.
    private func read() -> ArrowJoins.Changes? {
        defer { (isIndexed, stale) = (true, []) }
        guard isIndexed else {
            joins = ArrowJoins(of: editor)
            return nil
        }
        for id in stale { if let pair = courses[id] { lines[pair]?.color = nil } }
        return joins.read(stale, in: editor)
    }

    // MARK: What is closed

    private func whatIsClosed(in size: CGSize) -> Closed {
        var now = Closed()
        guard joins.all.count > ArrowStyle.closedCrowd else { return now }
        // What is seen: the view, or the whole board where that is smaller.
        let zoom = editor.camera.zoom, board = editor.shapeBounds, half = ArrowStyle.closedShare / zoom
        let seen = CGSize(width: min(size.width, board.width * zoom) * half, height: min(size.height, board.height * zoom) * half)
        for (id, grain) in joins.grains where grain * zoom < ArrowStyle.closedGrain {
            guard let box = joins.boxes[id], box.width < seen.width || box.height < seen.height else { continue }
            now.all.insert(id)
            if max(box.width, box.height) * zoom >= ArrowStyle.roomySide { now.roomy.insert(id) }
        }
        return now
    }

    // MARK: The lines

    /// What becomes of an arrow seen from afar: it is drawn as itself, or not at all, or it is one of those between two things.
    private enum Course {
        case itself, nowhere, between(ArrowPair)
    }

    private func course(of join: ArrowJoin) -> Course {
        guard joins.isPlaced(join.start), joins.isPlaced(join.end) else { return .itself }
        let from = joins.containers(of: join.start), to = joins.containers(of: join.end)
        let shared = zip(from, to).prefix { $0 == $1 }.count
        // Wholly inside a closed container that is too small to tell its cards apart: not drawn.
        let inside = from[..<shared].last(where: closed.all.contains)
        if let inside, !closed.roomy.contains(inside) { return .nowhere }
        let a = from[shared...].first(where: closed.all.contains) ?? join.start, b = to[shared...].first(where: closed.all.contains) ?? join.end
        // Between two rows of one shape, or a container and what it holds.
        guard a != b else { return closed.all.contains(a) && !closed.roomy.contains(a) ? .nowhere : .itself }
        return inside != nil || closed.all.contains(a) || closed.all.contains(b) ? .between(ArrowPair(a: a, b: b)) : .itself
    }

    /// Finds what these arrows go between again, makes the lines that changes, and gives the pairs of things those are between, with
    /// those that have none now.
    private func group(_ arrows: some Sequence<ShapeID>) -> Set<ArrowPair> {
        var pairs: Set<ArrowPair> = []
        for id in arrows {
            #if DEBUG
            arrowsGrouped += 1
            #endif
            if let was = courses.removeValue(forKey: id) {
                bunches[was]?.remove(id)
                pairs.insert(was)
            }
            leftOut.remove(id)
            switch joins.all[id].map(course) ?? .itself {
            case .itself: break
            case .nowhere: leftOut.insert(id)
            case .between(let pair):
                courses[id] = pair
                bunches[pair, default: []].insert(id)
                pairs.insert(pair)
            }
        }
        guard !pairs.isEmpty else { return pairs }
        for pair in pairs {
            if let was = lines.removeValue(forKey: pair) {
                was.isGone = true
                running[was.within.last, default: 0] -= 1
            }
            guard let bunch = bunches[pair], !bunch.isEmpty else {
                bunches[pair] = nil
                continue
            }
            guard let line = line(between: pair, for: bunch) else {
                leftOut.subtract(bunch)
                continue
            }
            lines[pair] = line
            leftOut.formUnion(bunch)
            running[line.within.last, default: 0] += 1
        }
        ordered.removeAll(where: \.isGone)
        ordered += pairs.compactMap { lines[$0] }
        ordered.sort { $0.order < $1.order }
        return pairs
    }

    /// The line for the arrows between two things: one for any at a closed container, and inside one for arrows at rows, or several.
    private func line(between pair: ArrowPair, for bunch: Set<ShapeID>) -> ArrowLine? {
        let arrows = bunch.compactMap { id in joins.all[id].map { (id: id, join: $0) } }.sorted { $0.join.order < $1.join.order }
        let isAtClosed = closed.all.contains(pair.a) || closed.all.contains(pair.b)
        guard let first = arrows.first, let bound = courses[first.id],
              isAtClosed || arrows.count > 1 || first.join.startsAtRow || first.join.endsAtRow else { return nil }
        // How many go as the first is bound, less those that go the other way.
        var balance = 0, isHeadedAtA = false, isHeadedAtB = false
        for (id, join) in arrows {
            let isTurned = courses[id]?.a != bound.a
            // Which way it goes; one with a head at both ends, or at neither, as it is bound.
            let isForth = join.goesForth || !join.goesBack
            balance += isForth != isTurned ? 1 : -1
            if isTurned ? join.goesBack : join.goesForth { isHeadedAtB = true }
            if isTurned ? join.goesForth : join.goesBack { isHeadedAtA = true }
        }
        let isForth = balance >= 0
        return ArrowLine(from: isForth ? bound.a : bound.b, to: isForth ? bound.b : bound.a, arrows: arrows.map(\.id), first: first.join.order,
                         isHeadedAtStart: isForth ? isHeadedAtA : isHeadedAtB, isHeadedAtEnd: isForth ? isHeadedAtB : isHeadedAtA,
                         within: zip(joins.containers(of: pair.a), joins.containers(of: pair.b)).prefix { $0 == $1 }.map(\.0))
    }

    /// Lays the lines between these pairs of things again, with those that moves.
    private func lay(_ pairs: Set<ArrowPair>) {
        guard !pairs.isEmpty else { return }
        let shapes = editor.shapeContext
        func end(at id: ShapeID, isHeaded: Bool) -> ArrowLineRun.End { .init(shape: id, box: shapes.frame(of: id) ?? .null, isHeaded: isHeaded) }
        let laid = layout.lay(pairs.map { pair in
            (pair, lines[pair].map { line in
                ArrowLineRun(from: end(at: line.from, isHeaded: line.isHeadedAtStart), to: end(at: line.to, isHeaded: line.isHeadedAtEnd),
                             order: line.order, isStraight: joins.holdsContainers(line.from) && joins.holdsContainers(line.to))
            })
        })
        #if DEBUG
        linesLaid += laid.count
        #endif
        for (pair, way) in laid {
            guard let line = lines[pair], line.way != way else { continue }
            (line.way, line.stretches) = (way, nil)
        }
    }

    // MARK: What leads out of the view

    /// Counts the arrows and the lines in view with an end out of it, and works out how each fades.
    private func thin(to view: CGRect) {
        (crowd, fades, gone) = (.none, [:], [])
        for line in ordered { line.fade = nil }
        guard !view.contains(editor.shapeBounds) else { return }
        let shapes = editor.shapeContext, counting = ArrowCrowd(view: view, thinning: 0)
        var count: CGFloat = 0, leading: [(id: ShapeID, start: CGPoint, end: CGPoint)] = []
        for record in editor.everyShape(in: view) where record.kind == Arrow.kind && !leftOut.contains(record.id) {
            guard let outline = shapes.geometry(of: record.id)?.outline, let start = outline.first, let end = outline.last else { continue }
            let leaving = counting.leaving(from: start, to: end)
            guard leaving > 0, view.contains(start) || view.contains(end) || openLine(outline, crosses: view) else { continue }
            leading.append((record.id, start, end))
            count += leaving
        }
        var leadingLines: [ArrowLine] = []
        for line in ordered {
            let way = line.way, leaving = counting.leaving(from: way.tail, to: way.tip)
            guard leaving > 0, view.contains(way.tail) || view.contains(way.tip) || way.meets(view) else { continue }
            leadingLines.append(line)
            count += leaving
        }
        crowd = ArrowCrowd(view: view, thinning: ArrowCrowd.thinning(of: count))
        guard crowd.thinning > 0 else { return }
        for arrow in leading {
            guard let fade = crowd.fade(from: arrow.start, to: arrow.end) else { continue }
            if fade.isGone { gone.insert(arrow.id) } else { fades[arrow.id] = fade }
        }
        for line in leadingLines { line.fade = crowd.fade(from: line.way.tail, to: line.way.tip) }
    }

    // MARK: Drawing them

    /// The lines in view, a stretch at a time, by the container each runs over.
    private func stretchesInView() -> [ShapeID?: [(line: ArrowLine, stretch: ArrowLine.Stretch)]] {
        if let painted { return painted }
        var found: [ShapeID?: [(line: ArrowLine, stretch: ArrowLine.Stretch)]] = [:]
        if let view = seen?.view {
            for line in ordered where line.isShown && line.way.bounds.touches(view) {
                for stretch in stretches(of: line) { found[stretch.over, default: []].append((line, stretch)) }
            }
        }
        painted = found
        return found
    }

    private func stretches(of line: ArrowLine) -> [ArrowLine.Stretch] {
        if let known = line.stretches { return known }
        let joined = Set(joins.containers(of: line.from) + joins.containers(of: line.to)), document = editor.document
        // The topmost first, and not its own ends, but for one that holds the other.
        let near = joins.boxes.filter { id, box in (id != line.from && id != line.to || joined.contains(id)) && box.touches(line.way.bounds) }
            .sorted { (document.index(of: $0.key) ?? 0) > (document.index(of: $1.key) ?? 0) }
        let found = line.way.parted(by: near.map(\.value)).map { part in
            let over = part.box.map { near[$0].key }
            return ArrowLine.Stretch(over: over, isBehind: over.map { !joined.contains($0) } ?? false, path: part.path, heads: part.heads)
        }
        line.stretches = found
        return found
    }

    /// The color most of a line's arrows have, nil for none of their own; in the appearance being drawn.
    private func color(of line: ArrowLine, isDark: Bool) -> CGColor? {
        if let known = line.color, known.isDark == isDark { return known.own }
        let book = editor.service(ColorBook.self)
        var counts: [(color: CGColor?, count: Int)] = []
        for id in line.arrows {
            let own = editor.document[id]?.typed(as: Arrow.self).flatMap { book?.colors(of: $0)?.solid }
            if let at = counts.firstIndex(where: { $0.color == own }) { counts[at].count += 1 } else { counts.append((own, 1)) }
        }
        let most = counts.map(\.count).max(), own = counts.first { $0.count == most }?.color
        line.color = ArrowLine.Color(isDark: isDark, own: own)
        return own
    }

    /// How strong a line is drawn: as its arrows are many, among those that run in a container it runs in, or in none.
    private func strength(of line: ArrowLine) -> CGFloat {
        ArrowStyle.lineStrength(of: line.arrows.count, among: line.within.reduce(running[nil] ?? 0) { $0 + (running[$1] ?? 0) })
    }

    private func merged(_ line: ArrowLine) -> MergedShapes {
        MergedShapes(shapes: line.arrows, path: line.way.path, width: ArrowStyle.lineWidth(of: line.arrows.count), title: self.title(of: line))
    }

    /// "12 arrows, from orders to billing"; one alone is said as it is.
    private func title(of line: ArrowLine) -> String {
        if line.arrows.count == 1, let only = editor.accessibleDescription(of: line.arrows[0]) { return only.label }
        let from = name(of: line.from), to = name(of: line.to)
        let run = line.isHeadedAtStart == line.isHeadedAtEnd ? ArrowStyle.accessibleRun(between: from, and: to) : ArrowStyle.accessibleRun(from: from, to: to)
        return [ConnectionsStyle.bundleKind(line.arrows.count), run].compactMap { $0 }.joined(separator: ", ")
    }

    private func name(of shape: ShapeID) -> String { editor.accessibleName(of: PartAddress(shape)) ?? "" }

    // MARK: At a shape

    /// A line as a part of what it ends at, by what is at its other end.
    private struct Part: Hashable {
        let other: ShapeID
    }

    /// The lines at a shape as its parts (⌥Tab), as its own arrows are (`connectionParts`): "12 arrows to billing", pressed as the line is
    /// clicked, its arrows lit while it has the focus. An arrow bound to the shape that has a line to itself is its part already.
    static func parts(of shape: ShapeID, in editor: CanvasEditor) -> [ShapePart] {
        guard merging(in: editor) != nil, let levels = editor.service(ArrowLevels.self) else { return [] }
        return levels.parts(of: shape)
    }

    private func parts(of shape: ShapeID) -> [ShapePart] {
        let box = editor.shapeContext.frame(of: shape)
        return layout.lines(at: shape).compactMap { lines[$0] }.sorted { $0.order < $1.order }.compactMap { line in
            let leaves = line.from == shape, arrows = line.arrows
            if arrows.count == 1, let join = joins.all[arrows[0]], join.start == shape || join.end == shape { return nil }
            let other = leaves ? line.to : line.from, name = name(of: other)
            return ShapePart(id: Part(other: other),
                             title: leaves ? ConnectionsStyle.arrows(arrows.count, to: name) : ConnectionsStyle.arrows(arrows.count, from: name),
                             role: .connection, rect: editor.connectionPartRect(of: line.way.outline, from: leaves, around: box), lights: arrows) { editor in
                editor.selectedShapeIDs = arrows.flatMap(editor.selectionUnit(of:))
            }
        }
    }
}

extension ArrowLevels: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        self.changes += 1
        if changes.replacedDocument { isIndexed = false } else { stale.formUnion(changes.shapeIDs) }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        changes += 1
        isIndexed = false
    }

    func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        changes += 1
        stale.formUnion(ids)
    }

    func shapeTintsDidChange(in editor: CanvasEditor) { for line in ordered { line.color = nil } }
}

extension ArrowLevels: ShapeMerging {
    func leavesOut(_ id: ShapeID) -> Bool { leftOut.contains(id) || gone.contains(id) }

    func opacity(of id: ShapeID, at point: CGPoint) -> CGFloat { fades[id]?.strength(at: point) ?? 1 }

    func merged(in rect: CGRect) -> [MergedShapes] { ordered.filter { $0.isShown && $0.way.meets(rect) }.map(merged) }

    func merged(at point: CGPoint) -> MergedShapes? {
        guard let zoom = seen?.zoom else { return nil }
        return ordered.last { line in
            let way = line.way, reach = way.width / 2 + ArrowStyle.hitMargin / zoom
            return line.isShown && way.bounds.insetBy(dx: -reach, dy: -reach).contains(point) && way.distance(to: point) <= reach
        }.map(merged)
    }

    func merged(for id: ShapeID) -> MergedShapes? { courses[id].flatMap { lines[$0] }.flatMap { $0.isShown ? merged($0) : nil } }

    /// A closed container's lines are what its shapes' arrows come to.
    func shapesSeen(as container: ShapeID) -> [ShapeID] {
        guard closed.all.contains(container) else { return [] }
        return editor.document.descendants(of: container, containingKinds: editor.registry.containingKinds)
    }

    func draw(over container: ShapeID?, in context: OverlayContext, opacity: CGFloat) {
        guard let here = stretchesInView()[container] else { return }
        let cg = context.cg, isDark = NSAppearance.currentDrawing().isDark
        cg.setLineJoin(.round)
        for (line, stretch) in here {
            let own = color(of: line, isDark: isDark), color = own ?? ArrowStyle.lineColor.cgColor, fade = line.fade
            let alpha = opacity * strength(of: line) * (own == nil ? 1 : ArrowStyle.lineColorStrength) * (stretch.isBehind ? ArrowStyle.lineBehindStrength : 1)
            cg.setStrokeColor(color)
            cg.setFillColor(color)
            cg.setLineWidth(line.way.width)
            cg.stroke(stretch.path, fading: fade, opacity: alpha)
            for head in stretch.heads {
                cg.setAlpha(alpha * (fade?.strength(at: head[0]) ?? 1))
                cg.addLines(between: head)
                cg.closePath()
                cg.fillPath()
            }
        }
    }
}

#if DEBUG
extension CanvasEditor {
    /// How many arrows have been grouped and how many lines laid for the board seen from afar (debug builds), for tests that hold what
    /// a commit costs.
    public var arrowsGrouped: Int { service(ArrowLevels.self)?.arrowsGrouped ?? 0 }
    public var arrowLinesLaid: Int { service(ArrowLevels.self)?.linesLaid ?? 0 }
}
#endif

extension ArrowStyle {
    // When a container is closed, seen from afar.
    /// Up to this many arrows bound at both ends, a board has no crowd of them, and none of its containers is closed.
    nonisolated static let closedCrowd = 100
    /// How tall a row is, world units, for what an arrow at one points at.
    nonisolated static let rowHeight: CGFloat = 24
    /// What a container's arrows point at can't be made out under this many view points.
    nonisolated static let closedGrain: CGFloat = 16
    /// One that is this much of what is seen, both ways, is what is being looked at, and is never closed.
    nonisolated static let closedShare: CGFloat = 0.5
    /// A closed container's cards can be told apart where its longer side is this many view points.
    nonisolated static let roomySide: CGFloat = 400
    // How strong a line is drawn. Among many (as many as make a crowd of arrows, `crowdFull`), it is as strong as its arrows are many,
    // from one to the sixteen it takes to be as strong as any; among few (`crowdFrom`), each is as strong as any. Less in a color of its
    // arrows' own, and where it passes behind a container that holds neither of its ends.
    static let lineColor = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.68 : 0.32, alpha: 1) }
    nonisolated static let lineFaintest: CGFloat = 0.35
    nonisolated static let lineStrongest: CGFloat = 0.95
    nonisolated static let lineStrongestCount: CGFloat = 16
    nonisolated static let lineColorStrength: CGFloat = 0.85
    nonisolated static let lineBehindStrength: CGFloat = 0.4
    nonisolated static func lineStrength(of count: Int, among lines: Int) -> CGFloat {
        let weight = min(1, log2(CGFloat(max(count, 1))) / log2(lineStrongestCount))
        return lineStrongest - (lineStrongest - lineFaintest) * (1 - weight) * ArrowCrowd.thinning(of: CGFloat(lines))
    }
}
