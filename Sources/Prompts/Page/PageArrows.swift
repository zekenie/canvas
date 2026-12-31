import AppKit
import Canvas
import Geometry
import Neighbors
import Palette
import Selection
import Titles

/// The arrow from a line of a page to the file it names. It's there because the words name the file: worked out from the links, never a shape
/// and never stored.
struct PageArrow: Equatable {
    /// The same while the page names the same file as many times.
    struct ID: Hashable, Sendable {
        let page: ShapeID
        let target: ShapeID
        /// Which of the page's arrows to that file, counted from its top.
        let line: Int
    }

    let id: ID
    /// The links of that line that go to the file.
    let links: [SkillLinks.Link]
    let path: String
    let route: PageRoute
}

/// Each skill's arrows, worked out once and again only when its files change, move or are laid out again.
@MainActor
final class PageArrows {
    private unowned let editor: CanvasEditor
    private var kept: [ShapeID: [PageArrow]] = [:]
    /// Where each page's links are on its card, from its corner: what takes laying out, so it's kept while the page and its links are the same.
    private var placed: [ShapeID: (links: [SkillLinks.Link], width: CGFloat, rects: [CGRect?])] = [:]
    /// How far under each file's top its arrows come in, which takes laying out too.
    private var entries: [ShapeID: CGFloat] = [:]

    init(editor: CanvasEditor) { self.editor = editor }

    /// Each page's places, read only once something is lit: a key typed in one page reads none of the others.
    private var places: [ShapeID: (text: String, rows: PageRows)] = [:]

    private func rows(of page: ShapeID) -> PageRows? {
        guard let file = editor.document[page]?.typed(as: SkillFile.self)?.props, file.isPage else { return nil }
        if let kept = places[page], kept.text == file.text { return kept.rows }
        let rows = PageSheet.rows(of: file.text)
        places[page] = (file.text, rows)
        return rows
    }

    /// The places of its page an arrow's words are in, and those of the file they name (none: the file as a whole, as where they name
    /// its title or a heading it hasn't got).
    func ends(of arrow: PageArrow) -> (from: [PartID], to: [PartID]) {
        guard let rows = rows(of: arrow.id.page) else { return ([], []) }
        let from = arrow.links.flatMap { rows.parts(at: $0.range.lowerBound) }
        let to = arrow.links.compactMap { $0.anchor.map(PageRows.id(heading:)) }
        guard to.count == arrow.links.count, let there = self.rows(of: arrow.id.target)?.rows, to.allSatisfy({ id in there.contains { $0.id == id } }) else { return (from, []) }
        return (from, to)
    }

    func arrows(in skill: ShapeID) -> [PageArrow] {
        if let kept = kept[skill] { return kept }
        let arrows = drawn(in: skill)
        kept[skill] = arrows
        return arrows
    }

    /// The arrows of the skills that are in a part of the board.
    func arrows(in rect: CGRect) -> [PageArrow] {
        editor.paintOrder(in: rect).flatMap { shape in
            shape.kind == Skill.kind ? arrows(in: shape.id).filter { $0.route.bounds.intersects(rect) } : []
        }
    }

    /// Those that leave one page.
    func arrows(from page: ShapeID) -> [PageArrow] {
        editor.document[page]?.container.map { arrows(in: $0).filter { $0.id.page == page } } ?? []
    }

    /// The arrow under a world point, where nothing that lies on its skill covers it.
    func arrow(at point: CGPoint) -> PageArrow? {
        let reach = PageArrowStyle.press / editor.camera.zoom
        let near = arrows(in: CGRect(x: point.x, y: point.y, width: 0, height: 0).insetBy(dx: -reach, dy: -reach))
        guard let arrow = near.filter({ $0.route.distance(to: point) <= reach }).min(by: { $0.route.distance(to: point) < $1.route.distance(to: point) }), let skill = editor.document[arrow.id.page]?.container else { return nil }
        guard let top = editor.shape(at: point), top != skill else { return arrow }
        return editor.shapeContext.containers(of: skill).contains(top) ? arrow : nil
    }

    private func files(in skill: ShapeID) -> [AnyShapeRecord] {
        editor.document.contents(of: skill, containingKinds: [Skill.kind]).compactMap { editor.document[$0] }.filter { $0.kind == SkillFile.kind }
    }

    private func drawn(in skill: ShapeID) -> [PageArrow] {
        guard let links = editor.skillLinks(in: skill) else { return [] }
        let context = editor.shapeContext
        let frames = Dictionary(uniqueKeysWithValues: files(in: skill).compactMap { file in context.frame(of: file).map { (file.id, $0) } })
        var arrows: [PageArrow] = []
        var pages: [ShapeID] = []
        for link in links.links where pages.last != link.from { pages.append(link.from) }
        for page in pages {
            // A card of one line shows none of its words, so nothing leaves it.
            guard let source = frames[page], editor.document[page]?.typed(as: SkillFile.self)?.props.fold != .line else { continue }
            let named = links.links(from: page).filter { $0.target != page && $0.target.map { frames[$0] != nil } == true }
            guard !named.isEmpty else { continue }
            var lines: [(target: ShapeID, line: CGRect, links: [SkillLinks.Link])] = []
            for (link, rect) in zip(named, places(of: named, on: page)) {
                guard let target = link.target, let rect else { continue }
                let line = rect.offsetBy(dx: source.minX, dy: source.minY)
                if let at = lines.firstIndex(where: { $0.target == target && abs($0.line.midY - line.midY) < 1 }) { lines[at].links.append(link) }
                else { lines.append((target, line, [link])) }
            }
            let targets = lines.map(\.target).reduce(into: [ShapeID]()) { if !$0.contains($1) { $0.append($1) } }
            let cards = targets.map { PageRoute.Card(frame: frames[$0]!, entry: entry(of: $0, in: frames[$0]!), room: room(of: $0, in: frames[$0]!)) }
            let others = frames.filter { $0.key != page && !targets.contains($0.key) }.map { room(of: $0.key, in: $0.value) }
            let asks = lines.map { line in PageRoute.Ask(y: line.line.midY + PageStyle.low, target: targets.firstIndex(of: line.target)!) }
            var counted: [ShapeID: Int] = [:]
            for (line, route) in zip(lines, PageRoute.between(source, asks: asks, to: cards, round: others)) {
                let at = counted[line.target, default: 0]
                counted[line.target] = at + 1
                arrows.append(PageArrow(id: PageArrow.ID(page: page, target: line.target, line: at), links: line.links,
                                        path: editor.document[line.target]?[TitleProperty.self] ?? "", route: route))
            }
        }
        return arrows
    }

    /// Where a file's arrows come in: at the middle of its first line's letters.
    private func entry(of file: ShapeID, in frame: CGRect) -> CGFloat {
        guard let record = editor.document[file]?.typed(as: SkillFile.self) else { return frame.midY }
        let entry = entries[file] ?? sheet(of: record).entry
        entries[file] = entry
        return frame.minY + min(entry, frame.height / 2 + PageStyle.low)
    }

    /// What of the board is a file's: its card, and its name over it, which a card of one line has on it.
    private func room(of file: ShapeID, in frame: CGRect) -> CGRect {
        let over = editor.document[file]?.typed(as: SkillFile.self)?.props.fold == .line ? 0 : PageArrowStyle.nameRoom
        return CGRect(x: frame.minX, y: frame.minY - over, width: frame.width, height: frame.height + over)
    }

    private func sheet(of record: ShapeRecord<SkillFile>) -> PageSheet {
        PageSheet.of(record, reading: editor.shapeContext.layoutInput(PageReading.key, of: record), looks: editor.service(PageLooks.self))
    }

    private func places(of links: [SkillLinks.Link], on page: ShapeID) -> [CGRect?] {
        guard let record = editor.document[page]?.typed(as: SkillFile.self) else { return links.map { _ in nil } }
        if let placed = placed[page], placed.links == links, placed.width == record.props.frame.width { return placed.rects }
        let rects = sheet(of: record).rects(of: links.map(\.range), in: record.props).map(\.first)
        placed[page] = (links, record.props.frame.width, rects)
        return rects
    }

    // MARK: What's kept

    private func forget() {
        kept = [:]
        placed = [:]
        entries = [:]
    }

    /// What was read of a file's layout.
    private func lose(_ id: ShapeID) {
        placed[id] = nil
        entries[id] = nil
    }

    private func forget(_ record: AnyShapeRecord) {
        if record.kind == Skill.kind { kept[record.id] = nil }
        if record.kind == SkillFile.kind, let skill = record.container { kept[skill] = nil }
    }
}

extension PageArrows: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.replacedDocument else { return forget() }
        // With nothing kept there is nothing to lose: a drag of thousands of shapes reads none of them.
        guard !(kept.isEmpty && placed.isEmpty && entries.isEmpty) else { return }
        for id in changes.shapeIDs {
            if !changes.moved.contains(id) { lose(id) }
            for record in [changes.before(id), editor.document[id]].compactMap({ $0 }) { forget(record) }
        }
    }

    func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        for record in ids.compactMap({ editor.document[$0] }) {
            lose(record.id)
            forget(record)
        }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { forget() }
}

/// Each skill's arrows, on its floor, so a card in an arrow's way covers it and no arrow is over anyone's words: in their light's color,
/// over the others, those on the way of what's lit, and in the accent the one the keys or the pointer are on.
struct PageArrowOverlay: CanvasOverlay {
    var space: OverlaySpace { .floor }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard let skill = context.floor, editor.document[skill]?.kind == Skill.kind, let arrows = editor.service(PageArrows.self) else { return }
        let shown = arrows.arrows(in: skill).filter { $0.route.bounds.intersects(context.visibleRect) }
        guard !shown.isEmpty else { return }
        let focused = editor.focusedPart?.id.base as? PageArrow.ID
        let pointed = editor.hoveredButton?.base as? PageArrow.ID
        // What an arrow is lit in: the accent while the keys or the pointer are on it, else the light it is on the way of, as a
        // connection's is (`lineTint`).
        let isLit = editor.mayTintLines
        let lit = shown.map { arrow -> NSColor? in
            if arrow.id == focused || arrow.id == pointed { return PromptStyle.accent }
            guard isLit else { return nil }
            let ends = arrows.ends(of: arrow)
            return editor.lineTint(from: arrow.id.page, at: ends.from, to: arrow.id.target, at: ends.to)
        }
        context.cg.saveGState()
        context.cg.setLineCap(.butt)
        context.cg.setLineJoin(.round)
        let rest = context.dimmedRestOpacity
        // Those as faint are one path, so where they run together while the board recedes they're no stronger for it.
        let unlit = Dictionary(grouping: zip(shown, lit).filter { $0.1 == nil }.map(\.0)) { min(rest, context.dimmedOpacity(of: $0.id.page)) }
        for (alpha, arrows) in unlit {
            context.cg.setAlpha(alpha)
            draw(arrows.map(\.route), PageArrowStyle.color, width: PageArrowStyle.width, in: context.cg)
        }
        for (arrow, color) in zip(shown, lit) {
            guard let color else { continue }
            context.cg.setAlpha(context.dimmedOpacity(of: arrow.id.page))
            draw([arrow.route], color, width: PageArrowStyle.litWidth, in: context.cg)
        }
        context.cg.restoreGState()
    }

    private func draw(_ routes: [PageRoute], _ color: NSColor, width: CGFloat, in cg: CGContext) {
        cg.setStrokeColor(color.cgColor)
        cg.setFillColor(color.cgColor)
        cg.setLineWidth(width)
        for route in routes { cg.addPath(route.line) }
        cg.strokePath()
        for route in routes { cg.addPath(route.tip) }
        cg.fillPath()
    }
}

@MainActor
enum PageArrowStyle {
    /// Solid, so lines that run together or cross are no darker for it.
    static let color = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.46 : 0.66, alpha: 1) }
    static let width: CGFloat = 1.25
    static let litWidth: CGFloat = 1.75
    /// The room over a card its name takes.
    static let nameRoom: CGFloat = 28
    /// In view points, how near one is pressed.
    static let press: CGFloat = 6
    static let removeLink = "Remove Link"
    /// The band on the place of a page the pointer is on, in view points and the accent's opacity: a table's row's.
    static let bandInset: CGFloat = 2
    static let bandRadius: CGFloat = 5
    static let bandOpacity: CGFloat = 0.16
    static func arrow(to path: String) -> String { "Arrow to \(path)" }
}

extension CanvasCommand {
    /// The link whose arrow has the keys taken out of its page.
    static let removeLink: CanvasCommand = "removeLink"
}

/// The place of a page the pointer is on (`PointedShape`), banded as the row a connection would start at is on a table, and as
/// far inside it as the core rings a row at a light's far end: what says which section or line the lights are of.
struct PageRowOverlay: CanvasOverlay {
    var space: OverlaySpace { .world }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard let row = editor.hoveredRow, let part = row.part, editor.document[row.shape]?.kind == SkillFile.kind, context.draws(row.shape),
              let frame = context.shapes.geometry(of: row.shape)?.parts.frame(part) else { return }
        let zoom = context.zoom, offset = context.worldDrawingOffset(of: row.shape), inset = PageArrowStyle.bandInset / zoom
        let rect = frame.rect.offsetBy(dx: offset.x, dy: offset.y).insetBy(dx: inset, dy: inset)
        guard rect.width > 0, rect.height > 0 else { return }
        let radius = min(PageArrowStyle.bandRadius / zoom, rect.width / 2, rect.height / 2)
        context.cg.setFillColor(PromptStyle.accent.withAlphaComponent(PageArrowStyle.bandOpacity).cgColor)
        context.cg.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.cg.fillPath()
    }
}
