import AppKit
import Canvas
import Geometry
import Selection

/// Per editor: which adornments each kind's shapes may show, found once per kind (the registry is
/// frozen), and what each shape shows, laid out: its labels made once, with their faces (text set
/// and measured, symbols' images), and kept until a commit names the shape or
/// `adornmentsDidChange` does. A shape drawn as a skeleton, zoomed out (`editor.drawsSkeleton(of:)`),
/// shows only its tab (`AdornmentPlacement.onTopEdge`): nothing else is made, drawn or pointed at for
/// it, a shape with no tab has nothing made at all, and what was kept goes as the canvas starts or stops
/// drawing skeletons, but for the shape being edited, drawn in full, which has its own.
/// Where they go is worked out when it's asked, from what's kept: it follows the zoom, and
/// geometry that follows other shapes, neither of which reaches a service. Tabs, which give way to each
/// other across shapes, are placed together for the shapes in a region (`tabs(in:)`: the view), and kept
/// while nothing they're placed by changes. Drawing and hit testing go through the same layout, so what
/// answers the pointer is what's drawn.
@MainActor
final class AdornmentState {
    private unowned let editor: CanvasEditor
    /// No plugin places any: nothing is looked at.
    let isEmpty: Bool
    /// Some adornment is clickable. Without one, no point is looked at for a button.
    private let hasButtons: Bool
    /// Some adornment is a tab (`AdornmentPlacement.onTopEdge`). Without one, a skeleton shows nothing and
    /// no tabs are placed.
    let hasTabs: Bool
    /// Who says how a part is lit (`AdornmentPartLooks`), found once.
    private let partLooks: [AdornmentPartLooks.Contribution]
    /// Each kind's tab contributions, found once.
    private var tabCandidatesKept: [ShapeKind: Bool] = [:]
    /// Each kind's row kept zoomed out (`ShapeRowsZoomedOut`), found once.
    private var rowCandidatesKept: [ShapeKind: RowZoomedOutContribution?] = [:]
    /// The tabs placed lately, newest last, and what each was placed for: the view's, and a few asked about
    /// a shape out of view, so asking about one doesn't throw the view's away.
    private var tabsKept: [(key: TabsKey, tabs: PlacedTabs)] = []
    /// The region the overlay last placed tabs for: what pointing and `adornmentFrames(of:)` place them
    /// for too, so what's hit is what's drawn.
    private var drawnTabRegion: CGRect?
    /// Counts what changes where a tab goes (a shape with a tab added, changed, removed or its labels
    /// forgotten; a shape in a container, whose row a tab gives way to; a board shown; the level of detail): tabs placed
    /// before it are placed again.
    private var generation = 0
    /// The shapes the tabs placed last are on, so a commit that removes one places them again.
    private var tabShapesPlaced: Set<ShapeID> = []
    /// The shapes in a container that the tabs placed last gave way to the rows of: a commit that removes one
    /// places them again (it is gone from the document, and its container's record is as it was: a child names its container).
    private var rowShapesPlaced: Set<ShapeID> = []
    /// A tab placed since the last `generation` rose off its edge: where it goes then is also what stands around it, a shape in no
    /// container too, so any commit places them again.
    private var tabRose = false
    /// Each kind's contributions in claim order: its own (and other plugins' for it), then those whose
    /// scope reaches it, less those of a type it has its own of; sorted by order, then first appearance.
    private var candidates: [ShapeKind: [AdornmentContribution]] = [:]
    /// Each shape's shown adornments (none, for most), laid out: its labels, each with its face.
    /// Dropped for the shapes each commit names and `adornmentsDidChange` names, and for all of them
    /// as the canvas starts drawing skeletons.
    private var kept: [ShapeID: LaidOutAdornments] = [:]
    /// The "+N" faces made, by text and place: the same on every shape.
    private var overflowFacesKept: [OverflowKey: AdornmentStyle.Face] = [:]
    /// The kinds' contributions at a label's lead, found once.
    private var leadCandidatesKept: [ShapeKind: [AdornmentContribution]] = [:]
    /// The faces measured for each lead label.
    private var leadFacesKept: [AdornmentLabel: AdornmentLead.Faces] = [:]
    /// What the layout input last answered the editor's geometry, by shape: for the shapes whose kind has a lead.
    private var leadAnswered: [ShapeID: LeadAnswer] = [:]
    /// The same, kept for the answer to be reused while the shape and what it reads are as they were (dropped as `kept` is).
    private var leadMemo: [ShapeID: LeadAnswer] = [:]
    /// The room `room(of:over:)` answered, by shape, and the revision it holds for.
    private var roomKept: [ShapeID: (band: CGRect, room: CGFloat)] = [:]
    private var roomRevision = -1
    #if DEBUG
    /// How many faces have been made: labels' text set and measured, symbols' images found.
    private(set) var facesMade = 0
    #endif

    init(editor: CanvasEditor) {
        self.editor = editor
        let contributions = editor.registry.contributions(to: ShapeAdornments.self)
        isEmpty = contributions.isEmpty
        hasButtons = contributions.contains { $0.value.click != nil }
        hasTabs = contributions.contains { $0.value.adornment.placement == .onTopEdge }
        partLooks = editor.registry.contributions(to: AdornmentPartLooks.self).map(\.value)
    }

    /// How a part of a shape's label is lit, on a ground its ink is read on: the first look anyone gives it.
    func partLook(for part: AdornmentPartID, on shape: ShapeID, ink: NSColor) -> AdornmentPartLook? {
        for look in partLooks { if let lit = look(editor, shape, part, { AdornmentStyle.isOnDark(ink) }) { return lit } }
        return nil
    }

    var keptCount: Int { kept.count }
    /// Those of them that show something: their faces are made.
    var keptShowingCount: Int { kept.values.reduce(0) { $0 + ($1.shown.isEmpty ? 0 : 1) } }

    // MARK: What a shape shows

    /// How far above its top edge a shape's adornments reach at 100% (`CanvasEditor.adornmentExtent(of:)`).
    func extent(of record: AnyShapeRecord) -> CGFloat {
        guard let box = record.box, let laidOut = laidOut(record, keeping: false) else { return 0 }
        return AdornmentLayout.extent(of: laidOut.items, in: box.width, height: box.height)
    }

    /// The adornments a shape shows, in claim order (its kind's candidates whose labels say
    /// something: text that isn't blank, or a symbol), each with its face; nil for none, and on a
    /// shape kept aside. Callers go by `editor.drawsSkeleton(of:)` first: a skeleton shows only its tab
    /// (`tabsOnly`), and not a placeholder's.
    func laidOut(_ record: AnyShapeRecord, keeping: Bool = true, tabsOnly: Bool = false) -> LaidOutAdornments? {
        guard !isEmpty, !record.isOpaque else { return nil }
        if tabsOnly, !hasTab(record.kind) { return nil }
        let candidates = candidates(for: record.kind)
        guard !candidates.isEmpty else { return nil }
        if keeping, let known = kept[record.id], known.tabsOnly == tabsOnly { return known.shown.isEmpty ? nil : known }
        let context = AdornmentContext(editor: editor)
        // Each contribution's labels that say something, one adornment each, in order; a group's
        // know how many follow them, for the "+N" chip that stands for them.
        var shown: [ShownAdornment] = []
        for (index, candidate) in candidates.enumerated() where !tabsOnly || candidate.adornment.placement == .onTopEdge {
            // A shape drawn as a skeleton says its tab's title alone.
            var labels = candidate.labels(record, context).filter { $0.showsSomething && !(tabsOnly && $0.isPlaceholder) }
            if tabsOnly { for position in labels.indices { labels[position].valuesAfter = nil } }
            for (position, label) in labels.enumerated() {
                shown.append(ShownAdornment(candidate, label: label, group: candidate.isGroup ? index : nil, remaining: labels.count - position))
            }
        }
        guard !shown.isEmpty else {
            if keeping {
                kept[record.id] = LaidOutAdornments(shown: [], items: [], faces: [], compactFaces: [], overflowFaces: [], leadLooks: [],
                                                    tabsOnly: tabsOnly)
            }
            return nil
        }
        let faces = shown.map { AdornmentStyle.face(of: $0.label, in: $0.id.placement) }
        let compactFaces: [AdornmentStyle.Face?] = shown.map { adornment in
            adornment.label.compactFace.map { AdornmentStyle.face(of: $0, in: adornment.id.placement) }
        }
        let overflowFaces: [AdornmentStyle.Face?] = shown.map { adornment in
            adornment.overflowLabel.map { overflowFace(of: $0, in: adornment.id.placement) }
        }
        #if DEBUG
        facesMade += faces.count + compactFaces.filter { $0 != nil }.count + overflowFaces.filter { $0 != nil }.count
        #endif
        let items = (0..<shown.count).map {
            shown[$0].item(width: faces[$0].width, compactWidth: compactFaces[$0]?.width, overflowWidth: overflowFaces[$0]?.width, parts: faces[$0].partsRoom)
        }
        let leadLooks: [[(label: AdornmentLabel, face: AdornmentStyle.Face)]] = shown.indices.map { index in
            guard shown[index].id.placement == .inLabelLead else { return [] }
            return [(shown[index].label, faces[index])] + shown[index].label.narrowerFaces.map { ($0, AdornmentStyle.face(of: $0, in: .inLabelLead)) }
        }
        let laidOut = LaidOutAdornments(shown: shown, items: items, faces: faces, compactFaces: compactFaces, overflowFaces: overflowFaces,
                                        leadLooks: leadLooks, tabsOnly: tabsOnly)
        if keeping { kept[record.id] = laidOut }
        return laidOut
    }

    /// These shapes' labels are made again when they're next asked for.
    func forget(_ ids: Set<ShapeID>) {
        for id in ids {
            kept[id] = nil
            leadMemo[id] = nil
        }
        if touchesTabs(ids) { placeTabsAgain() }
    }

    private func placeTabsAgain() {
        generation += 1
        tabRose = false
    }

    /// Whether any of these shapes has, or had, a tab, or is, or was, in a container: what changes where tabs go.
    private func touchesTabs<S: Sequence>(_ ids: S) -> Bool where S.Element == ShapeID {
        guard hasTabs else { return false }
        let kinds = editor.registry.containingKinds
        return ids.contains { id in
            tabShapesPlaced.contains(id) || rowShapesPlaced.contains(id)
                || editor.document[id].map { hasTab($0.kind) || editor.document.container(of: id, containingKinds: kinds) != nil } == true
        }
    }

    /// A kind's row kept zoomed out, which a container's tab gives way to: found once a kind.
    private func rowZoomedOut(_ kind: ShapeKind) -> RowZoomedOutContribution? {
        if let known = rowCandidatesKept[kind] { return known }
        let found = editor.registry.contributions(to: ShapeRowsZoomedOut.self, for: kind).first
        rowCandidatesKept[kind] = .some(found)
        return found
    }

    // MARK: Tabs

    /// Whether a kind's shapes may show a tab: some contribution it has is one. Found once a kind.
    private func hasTab(_ kind: ShapeKind) -> Bool {
        if let known = tabCandidatesKept[kind] { return known }
        let found = hasTabs && candidates(for: kind).contains { $0.adornment.placement == .onTopEdge }
        tabCandidatesKept[kind] = found
        return found
    }

    /// How far past a region tabs are placed with those in it, in view points, so one that a tab just
    /// outside it pushes along is placed as it would be with the region moved a little: the view's tabs
    /// are placed alike from frame to frame as it pans.
    static let tabMargin: CGFloat = 240

    /// Where the tabs of the shapes in `region` (world units: the view) and `tabMargin` past it go, each
    /// clear of the others: placed in rank, the outermost shape first (fewest containers, the core's
    /// containment), then the larger, then the higher, then the farther left; each slid along its edge past
    /// those placed before it (`AdornmentLayout.tabs`); an untitled shape's placeholder after every title, so
    /// a word that names nothing never pushes a name along. Only closed shapes have one. Kept while the
    /// region, the zoom, the shapes with tabs and their labels are as they were, so drawing a frame and
    /// pointing in it place them once. Costs a look at each shape in the region (a kind's lookup), and a
    /// sort of those with one.
    func tabs(in region: CGRect) -> PlacedTabs {
        let zoom = editor.camera.zoom
        let key = TabsKey(region: region, zoom: zoom, generation: generation, editing: editor.editingShapeID)
        if let known = tabsKept.last(where: { $0.key == key }) { return known.tabs }
        let unit = 1 / zoom, shapes = editor.shapeContext, document = editor.document, kinds = editor.registry.containingKinds
        let grown = region.insetBy(dx: -(Self.tabMargin + AdornmentLayout.tabHeight) * unit, dy: -(Self.tabMargin + AdornmentLayout.tabHeight) * unit)
        struct Asked {
            let id: ShapeID
            let order: Int
            let isPlaceholder: Bool
            let depth: Int
            let bounds: CGRect
            let request: AdornmentLayout.TabRequest
        }
        var asked: [Asked] = []
        // The shapes in a container, whatever the zoom: its tab gives way to their rows.
        var rows: [AnyShapeRecord] = []
        var rowsSeen: Set<ShapeID> = []
        for (order, record) in editor.paintOrder(in: grown).enumerated() {
            if document.container(of: record.id, containingKinds: kinds) != nil {
                rows.append(record)
                rowsSeen.insert(record.id)
            }
            guard hasTab(record.kind) else { continue }
            guard let geometry = shapes.geometry(of: record.id), geometry.isClosed, !geometry.bounds.isNull,
                  let laidOut = laidOut(record, tabsOnly: editor.drawsSkeleton(of: record.id)),
                  let index = laidOut.shown.firstIndex(where: { $0.id.placement == .onTopEdge }) else { continue }
            let bounds = geometry.bounds
            let rect = CGRect(x: bounds.minX / unit, y: bounds.minY / unit, width: bounds.width / unit, height: bounds.height / unit)
            asked.append(Asked(id: record.id, order: order, isPlaceholder: laidOut.shown[index].label.isPlaceholder,
                               depth: document.containers(of: record.id, containingKinds: kinds).count,
                               bounds: bounds, request: AdornmentLayout.TabRequest(shape: rect, item: laidOut.items[index],
                                                                                   staysFlat: record.id == key.editing,
                                                                                   trailing: AdornmentLayout.trailing(of: laidOut.items))))
        }
        let ranked = asked.sorted { a, b in
            if a.isPlaceholder != b.isPlaceholder { return b.isPlaceholder }
            if a.depth != b.depth { return a.depth < b.depth }
            let areas = (a.bounds.width * a.bounds.height, b.bounds.width * b.bounds.height)
            if areas.0 != areas.1 { return areas.0 > areas.1 }
            if a.bounds.minY != b.bounds.minY { return a.bounds.minY < b.bounds.minY }
            if a.bounds.minX != b.bounds.minX { return a.bounds.minX < b.bounds.minX }
            return a.order < b.order
        }
        var placed: [ShapeID: AdornmentLayout.Tab] = [:]
        // From the shape's top-left corner, as a slot is.
        func fromCorner(_ tab: AdornmentLayout.Tab, of asked: Asked) -> AdornmentLayout.Tab {
            var tab = tab
            tab.frame = tab.frame.offsetBy(dx: -asked.request.shape.minX, dy: -asked.request.shape.minY)
            return tab
        }
        // By their texts alone, risen too: what a tab says after its text never moves one, so it comes last.
        let requests = ranked.map(\.request)
        for (asked, tab) in zip(ranked, AdornmentLayout.textTabs(requests)) {
            if let tab { placed[asked.id] = fromCorner(tab, of: asked) }
        }
        var rowsNear: [ShapeID: [CGRect]] = [:]
        if !rows.isEmpty {
            // Where each tab would be with no other around it: where one that rises starts.
            var starts: [ShapeID: AdornmentLayout.Tab] = [:]
            for asked in ranked {
                if let alone = AdornmentLayout.tab(of: asked.request, clearOf: []) { starts[asked.id] = fromCorner(alone, of: asked) }
            }
            let values = Dictionary(uniqueKeysWithValues: ranked.compactMap { asked in asked.request.item.parts.map { (asked.id, $0.total) } })
            rowsNear = giveWay(to: rows, placed: &placed, starts: starts, values: values, unit: unit)
        }
        if requests.contains(where: { $0.item.parts != nil }) {
            var standing: [AdornmentLayout.Tab?] = [], beside: [Int: [CGRect]] = [:]
            for (index, asked) in ranked.enumerated() {
                guard var tab = placed[asked.id] else {
                    standing.append(nil)
                    continue
                }
                let isOnEdge = abs(tab.frame.minY + AdornmentLayout.tabHeight / 2) < 0.001
                tab.frame = tab.frame.offsetBy(dx: asked.request.shape.minX, dy: asked.request.shape.minY)
                standing.append(tab)
                guard let values = asked.request.item.parts, !tab.isTurned else { continue }
                var met = rowsNear[asked.id] ?? []
                // Off its edge, it is over what else is on the board.
                if !isOnEdge {
                    met += strangers(to: asked.id, in: CGRect(x: tab.frame.maxX * unit, y: tab.frame.minY * unit, width: values.total * unit, height: tab.frame.height * unit))
                }
                beside[index] = met.map { CGRect(x: $0.minX / unit, y: $0.minY / unit, width: $0.width / unit, height: $0.height / unit) }
            }
            for (asked, tab) in zip(ranked, AdornmentLayout.grown(standing, of: requests, beside: beside)) {
                if let tab { placed[asked.id]?.frame.size.width = tab.frame.width }
            }
        }
        let tabs = PlacedTabs(tabs: placed, shapes: asked.filter { placed[$0.id] != nil }.map(\.id), unit: unit)
        tabShapesPlaced.formUnion(asked.lazy.map(\.id))
        rowShapesPlaced.formUnion(rowsSeen)
        if tabsKept.count >= 4 { tabsKept.removeFirst() }
        tabsKept.append((key, tabs))
        return tabs
    }

    /// The containers' tabs, given way to the rows of the shapes they hold, at every zoom: a flat tab up off its edge, its bottom
    /// `spacing` above the highest row it meets, a turned one left of them (a pill is never moved off its own shape, a tab names
    /// something large). Containers deepest first, so a tab inside a container is a row of its tab; looked at again after each lift,
    /// three at most, since a lifted tab can meet a higher row. One that rises, or that a tab inside its container rose under, does it from
    /// its start (`starts`), not from where it was slid past the tab of a container around it: that one rises over it in turn, and
    /// a tab risen onto the edge of the container around it, with that one's own slid along, would read as its title.
    /// `values`: how long what a tab says after its text is, whole, view points. The rows near each container's tab and those values,
    /// world units: what the values stop before.
    private func giveWay(to rows: [AnyShapeRecord], placed: inout [ShapeID: AdornmentLayout.Tab], starts: [ShapeID: AdornmentLayout.Tab],
                         values: [ShapeID: CGFloat], unit: CGFloat) -> [ShapeID: [CGRect]] {
        let shapes = editor.shapeContext, document = editor.document, kinds = editor.registry.containingKinds
        let zoom = editor.camera.zoom, scale = AdornmentLayout.scale(atZoom: zoom), gap = AdornmentLayout.spacing * unit
        func world(_ tab: AdornmentLayout.Tab, _ origin: CGPoint) -> CGRect {
            CGRect(x: origin.x + tab.frame.minX * unit, y: origin.y + tab.frame.minY * unit, width: tab.frame.width * unit, height: tab.frame.height * unit)
        }
        // A tab's lift is at most a tab and a gap higher at a time: a row beyond that is no reason to look at it.
        let lift = (AdornmentLayout.tabHeight + AdornmentLayout.spacing) * unit
        var candidates: [ShapeID: [CGRect]] = [:]
        var inside: [ShapeID: [ShapeID]] = [:]
        var slots: [AdornmentLayout.Slot?] = []
        for record in rows {
            guard let geometry = shapes.geometry(of: record.id), geometry.isClosed, !geometry.bounds.isNull else { continue }
            let bounds = geometry.bounds
            let widest = CGRect(x: bounds.minX, y: bounds.minY - AdornmentLayout.rowReach * scale, width: bounds.width + AdornmentLayout.maxRun * scale,
                                height: AdornmentLayout.rowReach * scale)
            var found: [CGRect]?
            for container in document.containers(of: record.id, containingKinds: kinds) {
                guard let start = starts[container], let holder = shapes.geometry(of: container)?.bounds, !holder.isNull else { continue }
                if starts[record.id] != nil { inside[container, default: []].append(record.id) }
                var rect = world(placed[container] ?? start, holder.origin).union(world(start, holder.origin))
                if let values = values[container] { rect.size.width += values * unit }
                guard CGRect(x: rect.minX - lift - gap, y: rect.minY - lift - gap, width: rect.width + lift + 2 * gap, height: rect.height + lift + 2 * gap)
                    .intersects(widest) else { continue }
                if found == nil {
                    found = []
                    if editor.drawsSkeleton(of: record.id) {
                        if let row = rowZoomedOut(record.kind)?.row(record, editor) { found = [row.rect] }
                    } else if let laidOut = laidOut(record), let anchored = Self.anchored(of: record.id, in: shapes, zoom: zoom) {
                        self.slots(of: laidOut, id: record.id, anchored: anchored, scale: scale, tabs: nil, into: &slots)
                        found = laidOut.shown.indices.compactMap { index in
                            let placement = laidOut.shown[index].id.placement
                            guard placement != .onTopEdge, placement != .inLabelLead else { return nil }
                            return slots[index].map { $0.worldRect(in: bounds, scale: scale) }
                        }
                    }
                }
                candidates[container, default: []].append(contentsOf: found ?? [])
            }
        }
        func meets(_ rect: CGRect, _ row: CGRect) -> Bool {
            let nearly: CGFloat = 1e-6
            return rect.maxY > row.minY - gap + nearly && rect.minY < row.maxY + gap - nearly
                && rect.maxX > row.minX - gap + nearly && rect.minX < row.maxX + gap - nearly
        }
        var risen: Set<ShapeID> = []
        let deepest = starts.keys.map { ($0, document.containers(of: $0, containingKinds: kinds).count) }.sorted { $0.1 > $1.1 }
        for (container, _) in deepest {
            guard let start = starts[container], let origin = shapes.geometry(of: container)?.bounds.origin else { continue }
            let within = inside[container] ?? [], now = placed[container]
            var rows = candidates[container] ?? []
            for child in within {
                if let other = placed[child], let at = shapes.geometry(of: child)?.bounds.origin { rows.append(world(other, at)) }
            }
            let stoodOver = within.contains { risen.contains($0) }
            guard !rows.isEmpty, stoodOver || now.map({ tab in rows.contains { meets(world(tab, origin), $0) } }) == true else { continue }
            let ancestors = Set(document.containers(of: container, containingKinds: kinds))
            func clear(_ frame: CGRect) -> Bool {
                let world = CGRect(x: origin.x + frame.minX * unit, y: origin.y + frame.minY * unit, width: frame.width * unit, height: frame.height * unit)
                guard strangers(to: container, in: world).isEmpty else { return false }
                return !placed.contains { id, other in
                    guard id != container, !ancestors.contains(id), let holder = shapes.geometry(of: id)?.bounds, !holder.isNull else { return false }
                    return CGRect(x: holder.minX + other.frame.minX * unit, y: holder.minY + other.frame.minY * unit,
                                  width: other.frame.width * unit, height: other.frame.height * unit).intersects(world)
                }
            }
            /// `tab` up off the edge, or left where it is turned, clear of the rows; and whether nothing else is there. Where a flat one
            /// lands on another shape or tab and left of the container's edge doesn't, left of it (a shape's name over a neighbor's
            /// card takes its clicks); where both do, up still, the tab being the title. A tab of a container around it will rise
            /// above it in its turn.
            func raised(_ tab: AdornmentLayout.Tab) -> (tab: AdornmentLayout.Tab, isClear: Bool) {
                var up = tab
                for _ in 0..<3 {
                    let rect = world(up, origin), met = rows.filter { meets(rect, $0) }
                    guard !met.isEmpty else { break }
                    if up.isTurned {
                        up.frame.origin.x = (met.map(\.minX).min()! - gap - origin.x) / unit - up.frame.width
                    } else {
                        up.frame.origin.y = (met.map(\.minY).min()! - gap - origin.y) / unit - up.frame.height
                    }
                }
                if up.isTurned || clear(up.frame) { return (up, true) }
                var left = tab
                left.frame.origin.x = -AdornmentLayout.spacing - tab.frame.width
                return clear(left.frame) ? (left, true) : (up, false)
            }
            var rose = raised(start)
            // Its start is taken by a tab that won't rise over it (a neighbor's it was slid past): from where it was slid to.
            if !rose.isClear, let now, now.frame != start.frame { rose = raised(now) }
            guard rose.tab.frame != now?.frame else { continue }
            placed[container] = rose.tab
            risen.insert(container)
            tabRose = true
        }
        return candidates
    }

    /// The boxes of the closed shapes in `rect` (world units) that neither hold `container` nor are in it: what its tab would cover off
    /// its edge.
    private func strangers(to container: ShapeID, in rect: CGRect) -> [CGRect] {
        let shapes = editor.shapeContext, document = editor.document, kinds = editor.registry.containingKinds
        let around = Set(document.containers(of: container, containingKinds: kinds))
        return editor.paintOrder(in: rect).compactMap { other in
            guard other.id != container, !around.contains(other.id), !document.containers(of: other.id, containingKinds: kinds).contains(container),
                  let geometry = shapes.geometry(of: other.id), geometry.isClosed, geometry.bounds.intersects(rect) else { return nil }
            return geometry.bounds
        }
    }

    /// The tabs the overlay draws for the view it draws: kept as the region pointing goes by.
    func drawnTabs(in visible: CGRect) -> PlacedTabs {
        drawnTabRegion = visible
        return tabs(in: visible)
    }

    /// The region whose tabs are placed together for a shape or a point at `rect`: the one last drawn where
    /// `rect` meets it, so what's hit is what's drawn; else the view the editor has, where it meets it; else
    /// `rect` itself.
    func tabRegion(around rect: CGRect) -> CGRect {
        let near = rect.insetBy(dx: -1, dy: -1)
        if let drawn = drawnTabRegion, drawn.intersects(near) { return drawn }
        let size = editor.viewportSize
        if size.width > 0, size.height > 0 {
            let visible = editor.camera.toWorld(CGRect(origin: .zero, size: size))
            if visible.intersects(rect.insetBy(dx: -1, dy: -1)) { return visible }
        }
        return rect
    }

    /// A shape's tab into its slot, where it was placed (`tabs(in:)`).
    private func placeTab(of laidOut: LaidOutAdornments, id: ShapeID, tabs: PlacedTabs?, into slots: inout [AdornmentLayout.Slot?]) {
        guard let tabs, let tab = tabs.tabs[id], let index = laidOut.shown.firstIndex(where: { $0.id.placement == .onTopEdge }) else { return }
        slots[index] = AdornmentLayout.Slot(frame: tab.frame, isFromRight: false, tabUnit: tabs.unit, isTurned: tab.isTurned)
    }

    // MARK: A label's lead

    /// What the lead of a shape's label says its faces are, answered for the layout input geometry reads
    /// (`AdornmentLead.faces`): from the first of the shape's contributions at `inLabelLead` that shows anything.
    /// Nil for a shape with none, which is what a kind that places none costs: a lookup. `recording` (the editor's own
    /// reading, not a transaction's) keeps the answer, so that a change of what the pill says with no commit to the shape
    /// can tell the layout (`leadsMayHaveChanged`). Faces are measured once for each label.
    func leadFaces(of record: AnyShapeRecord, recording: Bool) -> AdornmentLead.Faces? {
        let leads = leadCandidates(for: record.kind)
        guard !leads.isEmpty, !isEmpty else { return nil }
        // A shape that only moved (a note it is bound to was dragged) has the answer it had, as its labels are: kept until a commit names it
        // or `adornmentsDidChange` does.
        if recording, let known = leadMemo[record.id] { return known.faces }
        let faces = leadFaces(of: record, among: leads)
        if recording {
            leadAnswered[record.id] = LeadAnswer(faces: faces, revision: editor.revision)
            leadMemo[record.id] = LeadAnswer(faces: faces, revision: editor.revision)
        }
        return faces
    }

    private func leadFaces(of record: AnyShapeRecord, among leads: [AdornmentContribution]) -> AdornmentLead.Faces? {
        let context = AdornmentContext(editor: editor)
        for lead in leads {
            guard let label = lead.labels(record, context).first(where: \.showsSomething) else { continue }
            if let known = leadFacesKept[label] { return known }
            let ladder = [label] + label.narrowerFaces
            let sizes = ladder.map { label -> CGSize in
                let face = AdornmentStyle.face(of: label, in: .inLabelLead)
                return CGSize(width: face.width, height: face.height(in: .inLabelLead))
            }
            let faces = AdornmentLead.Faces(sizes: sizes, tint: label.tint)
            if leadFacesKept.count >= 512 { leadFacesKept.removeAll(keepingCapacity: true) }
            leadFacesKept[label] = faces
            return faces
        }
        return nil
    }

    private func leadCandidates(for kind: ShapeKind) -> [AdornmentContribution] {
        if let known = leadCandidatesKept[kind] { return known }
        let found = candidates(for: kind).filter { $0.adornment.placement == .inLabelLead }
        leadCandidatesKept[kind] = found
        return found
    }

    /// What the pill of these shapes says may have changed with no commit to them (a type renamed, a field added, a
    /// check that turned): the shapes whose answer is not what geometry last read are laid out again, once every
    /// service has settled the change being delivered, if one is (`onceSettled`: a pill's label asks other plugins'
    /// services), and the select tool then looks again under the pointer, its buttons where the pills are now.
    func leadsMayHaveChanged(_ ids: Set<ShapeID>) {
        guard !leadAnswered.isEmpty, !ids.isEmpty else { return }
        let asked = !leadsToLookAt.isEmpty
        leadsToLookAt.formUnion(ids)
        guard !asked else { return }
        editor.onceSettled { [weak self] in self?.lookAtLeadsToldOf() }
    }

    /// The leads told of (`leadsMayHaveChanged`), looked at once every service has settled.
    private var leadsToLookAt: Set<ShapeID> = []

    private func lookAtLeadsToldOf() {
        let ids = leadsToLookAt
        leadsToLookAt = []
        var moved: [ShapeID] = []
        for id in ids {
            guard let known = leadAnswered[id], let record = editor.document[id] ?? editor.shape(inFile: id) else { continue }
            let leads = leadCandidates(for: record.kind)
            if leadFaces(of: record, among: leads) != known.faces { moved.append(id) }
        }
        guard !moved.isEmpty else { return }
        editor.shapesDidChangeLayout(moved)
        editor.canvasButtonsDidChange()
    }

    /// What was answered, and as of which commit.
    private struct LeadAnswer {
        let faces: AdornmentLead.Faces?
        let revision: Int
    }

    /// A group's "+N" face: the same text, in the same place, is the same face on every shape, so it is made
    /// once (measuring text is what a face costs).
    private func overflowFace(of label: AdornmentLabel, in placement: AdornmentPlacement) -> AdornmentStyle.Face {
        let key = OverflowKey(text: label.text ?? "", placement: placement)
        if let known = overflowFacesKept[key] { return known }
        let face = AdornmentStyle.face(of: label, in: placement)
        if overflowFacesKept.count < 64 { overflowFacesKept[key] = face }
        return face
    }

    private struct OverflowKey: Hashable {
        let text: String
        let placement: AdornmentPlacement
    }

    private func candidates(for kind: ShapeKind) -> [AdornmentContribution] {
        if let known = candidates[kind] { return known }
        let registry = editor.registry
        guard registry.definition(for: kind) != nil else { return [] }
        // A kind's own come first, so each takes the place of a scoped one of its type; then each goes
        // where its order puts it, counted from there.
        var seen = Set<AdornmentID>()
        let found = OrderRule.arranged(registry.contributions(to: ShapeAdornments.self, for: kind).filter { seen.insert($0.adornment).inserted }) {
            ($0.adornment.anchor, $0.adornment.order)
        }
        candidates[kind] = found
        return found
    }

    /// Whether a shape in `AdornmentLayout.area(showing:scale:)` can have an adornment in `visible`: nothing is made, laid out or
    /// drawn for one that cannot. The area is the widest case (a row slid along a slanted open shape reaches 400 view points
    /// either way), which a closed shape has no part in: its own reach is `AdornmentLayout.reach(ofClosed:scale:)`. An open
    /// shape stays.
    func mayShow(_ record: AnyShapeRecord, in visible: CGRect, scale: CGFloat, shapes: ShapeContext) -> Bool {
        guard let geometry = shapes.geometry(of: record.id), !geometry.outline.isEmpty, !geometry.bounds.isNull else { return false }
        guard geometry.isClosed else { return true }
        return visible.intersects(AdornmentLayout.reach(ofClosed: geometry.bounds, scale: scale))
    }

    // MARK: Where

    /// The rect a shape's adornments are laid out against, in world units, at `zoom`: a closed
    /// shape's bounds. An open shape's (a wire's), its label's if it has one (`geometry.label`:
    /// the chips sit above the words), else the middle of its outline, a point; and either widened
    /// about its center to `minAnchorWidth` view points where it is narrower, so a row of chips has
    /// room. Nil for a shape without an outline (nothing drawn), which has none.
    static func anchor(of id: ShapeID, in shapes: ShapeContext, zoom: CGFloat) -> CGRect? {
        anchored(of: id, in: shapes, zoom: zoom)?.rect
    }

    /// A shape's anchor, and for an open shape the slope of its chord (the outline's first point to its last:
    /// dy / dx in world units, y down; 0 when level or a point, infinite when upright), which slides what is
    /// laid out against the anchor clear of its body. Nil slope for a closed shape: nothing is read for it.
    struct Anchored {
        let rect: CGRect
        let slope: CGFloat?
        /// An open shape with no label: the anchor is a point widened, and the row is centred on it.
        var isPoint = false
        /// The room its geometry keeps at the start of its label for a pill (`ShapeGeometry.labelLead`).
        var lead: CGRect?
    }

    static func anchored(of id: ShapeID, in shapes: ShapeContext, zoom: CGFloat) -> Anchored? {
        guard let geometry = shapes.geometry(of: id), !geometry.outline.isEmpty, !geometry.bounds.isNull else { return nil }
        if geometry.isClosed { return Anchored(rect: geometry.bounds, slope: nil) }
        let label = geometry.label.flatMap { $0.isNull ? nil : $0 }
        var anchor = label ?? CGRect(origin: geometry.outline[geometry.outline.count / 2], size: .zero)
        let least = AdornmentLayout.minAnchorWidth * AdornmentLayout.scale(atZoom: zoom)
        if anchor.width < least { anchor = CGRect(x: anchor.midX - least / 2, y: anchor.minY, width: least, height: anchor.height) }
        var slope: CGFloat = 0
        if let first = geometry.outline.first, let last = geometry.outline.last {
            let dx = last.x - first.x, dy = last.y - first.y
            if dx != 0 { slope = dy / dx } else if dy != 0 { slope = .infinity }
        }
        return Anchored(rect: anchor, slope: slope, isPoint: label == nil, lead: label == nil ? nil : geometry.labelLead)
    }

    /// A shape's adornments' slots, into `slots`: the layout against its anchor, and the slope of an open shape's
    /// chord, which slides the row clear of its body (a closed shape reads nothing of the sort); its tab where
    /// `tabs` placed it (none where they didn't).
    /// Returns how far the row slid, in view points (`AdornmentLayout.slots`).
    @discardableResult
    func slots(of laidOut: LaidOutAdornments, id: ShapeID, anchored: Anchored, scale: CGFloat, tabs: PlacedTabs?,
               into slots: inout [AdornmentLayout.Slot?]) -> CGFloat {
        let slant = anchored.slope.map {
            AdornmentLayout.Slant(anchorHeight: anchored.rect.height / scale, slope: $0, maxSlide: AdornmentLayout.slideLimit(atScale: scale),
                                  centersRow: anchored.isPoint)
        }
        // The row over the shape's own tab rides on it, lifted or not.
        let tabTop = tabs?.tabs[id].map { $0.isTurned ? -AdornmentLayout.tabHeight / 2 : $0.frame.minY * tabs!.unit / scale } ?? -AdornmentLayout.tabHeight / 2
        let width = anchored.rect.width / scale
        // Where the shape's own flat tab ends, which what stands by it goes after.
        let tabEnd = tabs?.tabs[id].flatMap { $0.isTurned ? nil : $0.frame.maxX * tabs!.unit / scale }
        // A title that would be cut at the shape's right edge runs on past it over what the board leaves free.
        var run: CGFloat = 0
        if anchored.slope == nil {
            let wanted = AdornmentLayout.wantedRun(of: laidOut.items, width: width)
            if wanted > 0 {
                let rowTop = (laidOut.hasTab ? tabTop - AdornmentLayout.tabRowLift : -AdornmentLayout.rowGap) - AdornmentLayout.rowHeight
                let band = CGRect(x: anchored.rect.maxX, y: anchored.rect.minY + rowTop * scale, width: wanted * scale, height: AdornmentLayout.rowHeight * scale)
                let free = clearRun(of: id, over: band)
                run = free == band.width ? wanted : free / scale
            }
        }
        let shift = AdornmentLayout.slots(of: laidOut.items, width: width, slant: slant, run: run, tabTop: tabTop, tabEnd: tabEnd, into: &slots)
        placeLeads(of: laidOut, in: anchored, into: &slots)
        if laidOut.hasTab { placeTab(of: laidOut, id: id, tabs: tabs, into: &slots) }
        return shift
    }

    /// `clearRun` of a band, kept for the shape until a commit: a pan changes neither the band nor what is around it. Asked of every plate
    /// in view each frame.
    func room(of id: ShapeID, over band: CGRect, reach: CGFloat) -> CGFloat {
        if roomRevision != editor.revision || roomKept.count >= 8192 {
            roomKept.removeAll(keepingCapacity: true)
            roomRevision = editor.revision
        }
        if let known = roomKept[id], known.band == band { return known.room }
        let room = clearRun(of: id, over: band, reach: reach)
        roomKept[id] = (band, room)
        return room
    }

    /// How much of `band` (world units: the row, right of a closed shape), from its left, no other closed shape's body or row is in, with
    /// `spacing` kept clear of it, in world units. A shape that starts at or left of the band's start leaves none, as does one that
    /// holds this shape (a container, what it lies on is not in its way); an open shape (an arrow) is not in the way. A shape's
    /// row is over its top as far as `rowReach`, which covers a tab on its edge, so no lifted tab is read; one that is no container's
    /// is over it by `reach` at most.
    func clearRun(of id: ShapeID, over band: CGRect, reach: CGFloat = .infinity) -> CGFloat {
        let scale = AdornmentLayout.scale(atZoom: editor.camera.zoom)
        let shapes = editor.shapeContext, gap = AdornmentLayout.spacing * scale, row = AdornmentLayout.rowReach * scale, label = min(reach, row)
        let mine = shapes.geometry(of: id)?.bounds ?? .null
        var end = band.maxX
        let around = CGRect(x: band.minX - gap, y: band.minY - gap, width: band.width + 2 * gap, height: band.height + 2 * gap + row)
        for other in editor.paintOrder(in: around) where other.id != id {
            guard let geometry = shapes.geometry(of: other.id), geometry.isClosed, !geometry.bounds.isNull, mine.isNull || !geometry.bounds.contains(mine) else { continue }
            let box = geometry.bounds, reach = editor.registry.isContainer(other) ? row : label
            guard box.maxY > band.minY, box.minY - reach < band.maxY, box.maxX > band.minX, box.minX - gap < end else { continue }
            end = box.minX - gap
            if end <= band.minX { return 0 }
        }
        // Free to its end, exactly as wide as was asked: the difference of the edges may come out a hair less, which is no room for it.
        return end == band.maxX ? band.width : end - band.minX
    }

    /// The lead of the shape's label, where its geometry kept room for it, in the face that room is the size of;
    /// nothing where the geometry kept none. The room is the first one's that shows anything (`leadFaces(of:among:)`): any other is left out.
    private func placeLeads(of laidOut: LaidOutAdornments, in anchored: Anchored, into slots: inout [AdornmentLayout.Slot?]) {
        guard let lead = anchored.lead, let index = laidOut.shown.firstIndex(where: { $0.id.placement == .inLabelLead }) else { return }
        var best = 0, nearest = CGFloat.infinity
        for (face, look) in laidOut.leadLooks[index].enumerated() {
            let size = CGSize(width: look.face.width, height: look.face.height(in: .inLabelLead))
            let distance = abs(size.width - lead.width) + abs(size.height - lead.height)
            if distance < nearest { (best, nearest) = (face, distance) }
        }
        slots[index] = AdornmentLayout.Slot(frame: CGRect(origin: .zero, size: lead.size), isFromRight: false, lead: (lead, best))
    }

    /// The anchor of a shape moved along with its row: where something that hangs from the row hangs (a card, a
    /// menu), world units. The anchor itself where the row did not slide, nothing is shown, or the shape is closed.
    func rowAnchor(of id: ShapeID) -> CGRect? {
        let shapes = editor.shapeContext, zoom = editor.camera.zoom
        guard let anchored = Self.anchored(of: id, in: shapes, zoom: zoom) else { return nil }
        guard anchored.slope != nil, let record = editor.document[id], !editor.drawsSkeleton(of: id), let laidOut = laidOut(record) else { return anchored.rect }
        let scale = AdornmentLayout.scale(atZoom: zoom)
        var slots: [AdornmentLayout.Slot?] = []
        let shift = self.slots(of: laidOut, id: id, anchored: anchored, scale: scale, tabs: nil, into: &slots)
        return anchored.rect.offsetBy(dx: shift * scale, dy: 0)
    }

    /// Where a shape's adornments are now, in world units: on a shape drawn as a skeleton, only its tab.
    func frames(of record: AnyShapeRecord) -> [AdornmentFrame] {
        let shapes = editor.shapeContext, zoom = editor.camera.zoom
        let skeleton = editor.drawsSkeleton(of: record.id)
        guard !skeleton || hasTabs, let laidOut = laidOut(record, tabsOnly: skeleton),
              let anchored = Self.anchored(of: record.id, in: shapes, zoom: zoom) else { return [] }
        let anchor = anchored.rect, scale = AdornmentLayout.scale(atZoom: zoom)
        let tabs = laidOut.hasTab ? self.tabs(in: tabRegion(around: anchor)) : nil
        var slots: [AdornmentLayout.Slot?] = []
        self.slots(of: laidOut, id: record.id, anchored: anchored, scale: scale, tabs: tabs, into: &slots)
        return laidOut.shown.indices.compactMap { index in
            slots[index].map { slot in
                let (label, face) = laidOut.look(of: index, in: slot)
                let rect = slot.worldRect(in: anchor, scale: scale), parts = parts(of: label, face: face, in: slot, anchor: anchor, scale: scale)
                var text = rect
                if let values = face.partsRoom, !slot.isTurned { text.size.width = min(rect.width, (face.width - values.total) * slot.unit(scale)) }
                return AdornmentFrame(adornment: laidOut.shown[index].id, label: label, rect: rect, textRect: text, isOverflow: slot.isOverflow, parts: parts)
            }
        }
    }

    /// The parts a label says where it is placed, in world units.
    private func parts(of label: AdornmentLabel, face: AdornmentStyle.Face, in slot: AdornmentLayout.Slot, anchor: CGRect, scale: CGFloat) -> [AdornmentFrame.Part] {
        guard face.partsRoom != nil || label.ownPart != nil else { return [] }
        let corner = slot.corner(in: anchor), unit = slot.unit(scale)
        return AdornmentStyle.placedParts(of: label, face: face, in: slot.frame, turned: slot.isTurned).map {
            $0.framed(at: corner, unit: unit, set: .label)
        }
    }

    // MARK: Pointing

    /// The front-most adornment within `hitMargin` of a world point, of the shapes `include`
    /// accepts, where they are (not where a shake draws them), as it's drawn: of one shape's, the
    /// nearest. On a shape drawn as a skeleton, only its tab.
    func hit(at point: CGPoint, where include: (AnyShapeRecord) -> Bool) -> AdornmentHit? {
        guard !isEmpty, !editor.drawsSkeletons || editor.editingShapeID != nil || hasTabs else { return nil }
        let zoom = editor.camera.zoom, scale = AdornmentLayout.scale(atZoom: zoom), shapes = editor.shapeContext
        let at = CGRect(origin: point, size: .zero)
        let near = at.insetBy(dx: -AdornmentLayout.hitMargin * scale, dy: -AdornmentLayout.hitMargin * scale)
        // Zoomed out, only tabs and the shape being edited show anything: with none edited, only the tabs near the point.
        var area = editor.drawsSkeletons && editor.editingShapeID == nil ? at : AdornmentLayout.area(around: point, scale: scale)
        // A tab may be well off its shape's edge (`giveWay`), so its shape is found by the tab.
        let tabs = hasTabs ? self.tabs(in: tabRegion(around: at)) : nil
        if let tabs {
            let reach = AdornmentLayout.hitMargin * tabs.unit
            for (id, tab) in tabs.tabs {
                guard let corner = shapes.geometry(of: id)?.bounds.origin,
                      CGRect(x: corner.x + tab.frame.minX * tabs.unit, y: corner.y + tab.frame.minY * tabs.unit, width: tab.frame.width * tabs.unit,
                             height: tab.frame.height * tabs.unit).insetBy(dx: -reach, dy: -reach).contains(point) else { continue }
                area = area.union(CGRect(origin: corner, size: .zero))
            }
        }
        for record in editor.paintOrder(in: area).reversed() where include(record) {
            let skeleton = editor.drawsSkeleton(of: record.id), hasTab = tabs?.tabs[record.id] != nil
            guard skeleton ? hasTab : hasTab || mayShow(record, in: near, scale: scale, shapes: shapes),
                  let laidOut = laidOut(record, tabsOnly: skeleton),
                  let anchored = Self.anchored(of: record.id, in: shapes, zoom: zoom) else { continue }
            let anchor = anchored.rect
            var nearest: (index: Int, distance: CGFloat, isOverflow: Bool, local: CGPoint, slot: AdornmentLayout.Slot)?
            var slots: [AdornmentLayout.Slot?] = []
            self.slots(of: laidOut, id: record.id, anchored: anchored, scale: scale, tabs: tabs, into: &slots)
            for (index, slot) in slots.enumerated() {
                guard let slot else { continue }
                let corner = slot.corner(in: anchor), unit = slot.unit(scale)
                let local = CGPoint(x: (point.x - corner.x) / unit, y: (point.y - corner.y) / unit)
                // A tab is a rounded rect with a tab's corners; the rest are capsules.
                let distance = slot.tabUnit == nil ? AdornmentLayout.distance(from: local, to: slot.frame)
                                                   : AdornmentLayout.distance(from: local, to: slot.frame, radius: AdornmentLayout.tabRadius)
                if distance <= AdornmentLayout.hitMargin, distance < nearest?.distance ?? .infinity { nearest = (index, distance, slot.isOverflow, local, slot) }
            }
            if let nearest {
                return AdornmentHit(shape: record.id, adornment: laidOut.shown[nearest.index], isOverflow: nearest.isOverflow,
                                    part: part(at: nearest.local, in: nearest.slot, of: laidOut, index: nearest.index))
            }
        }
        return nil
    }

    /// The part of an adornment's label a point is on, `local` in the slot's space: a word that is a place of its own, else the part
    /// it is in. Nil off every part.
    private func part(at local: CGPoint, in slot: AdornmentLayout.Slot, of laidOut: LaidOutAdornments, index: Int) -> AdornmentPartID? {
        let (label, face) = laidOut.look(of: index, in: slot)
        guard face.partsRoom != nil || label.ownPart != nil else { return nil }
        // A point a little over or under a part, or past a dot, is still on it, as it is on the label.
        let margin = AdornmentLayout.hitMargin
        func isOn(_ box: CGRect) -> Bool { box.insetBy(dx: face.partsRoom == nil ? -margin : 0, dy: -margin).contains(local) }
        for part in AdornmentStyle.placedParts(of: label, face: face, in: slot.frame, turned: slot.isTurned) {
            if let word = part.words.first(where: { $0.id != nil && isOn($0.box) }) { return word.id }
            if isOn(part.rect) { return part.id }
        }
        return nil
    }

    /// The front-most shape, of those `include` accepts, with an adornment under a world point, and the part of it the point is on: the
    /// shape a press, a hover or a right-click there is on (`DecorationHits`).
    func decorationHit(at point: CGPoint, where include: (AnyShapeRecord) -> Bool) -> (shape: ShapeID, part: AdornmentPartID?)? {
        hit(at: point, where: include).map { ($0.shape, $0.part) }
    }

    /// The clickable adornment under a view point: what the select tool clicks there
    /// (`CanvasButtons`). Only when the front-most adornment there is one, so a front shape's pill
    /// over a back shape's lock takes the press, as it's drawn over it.
    func button(atViewPoint point: CGPoint) -> AdornmentButton? {
        // A part of a pill that is a button (a relationship's value) is pressed before the button.
        guard hasButtons, let hit = hit(at: editor.camera.toWorld(point), where: { _ in true }), hit.adornment.isClickable, hit.part == nil else { return nil }
        return AdornmentButton(hit.adornment.id, on: hit.shape, tag: hit.isOverflow ? nil : hit.adornment.label.tag, isOverflow: hit.isOverflow)
    }

    /// A click on a clickable adornment: its type's `click`.
    func click(_ button: AdornmentButton) {
        guard let record = editor.document[button.shape],
              let click = candidates(for: record.kind).first(where: { $0.adornment == button.adornment })?.click else { return }
        click(clickOn(button, of: record), editor)
    }

    /// What a clickable adornment says it is, for the tooltip: its type's `help`, asked of the one button
    /// hovered. Nil for a shape or an adornment that's gone.
    func help(of button: AdornmentButton) -> String? {
        guard let record = editor.document[button.shape],
              let help = candidates(for: record.kind).first(where: { $0.adornment == button.adornment })?.help else { return nil }
        return help(clickOn(button, of: record), editor)
    }

    private func clickOn(_ button: AdornmentButton, of record: AnyShapeRecord) -> AdornmentClick {
        let rect = frames(of: record).first { $0.adornment == button.adornment && $0.tag == button.tag && $0.isOverflow == button.isOverflow }?.rect ?? .null
        return AdornmentClick(shape: button.shape, tag: button.tag, rect: rect, isOverflow: button.isOverflow)
    }
}

extension AdornmentState: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        // A shape that only moved (a drag) has the labels it had: they are laid out against its bounds when
        // asked, never kept at a place. Everything else a commit touched is made again.
        for id in changes.added {
            kept[id] = nil
            leadMemo[id] = nil
        }
        for id in changes.removed {
            kept[id] = nil
            leadAnswered[id] = nil
            leadMemo[id] = nil
        }
        // A shape the commit changed has its geometry worked out again, with an answer of its own: what was answered before this
        // commit (not what a service that heard before this one asked for during it) is void.
        if !leadAnswered.isEmpty {
            for id in changes.edited where leadAnswered[id].map({ $0.revision < editor.revision }) == true {
                leadAnswered[id] = nil
            }
        }
        for id in changes.changed where !changes.moved.contains(id) {
            kept[id] = nil
            leadMemo[id] = nil
        }
        if tabRose || touchesTabs(changes.added) || touchesTabs(changes.changed) || touchesTabs(changes.removed) { placeTabsAgain() }
    }

    /// Another board is shown: what the board left's shapes showed goes, and the shown board's
    /// labels are made as they're asked for, as the first read of a board's makes them. Kept per board
    /// on purpose, it would cost more than it saves: labels are made only for the shapes a frame
    /// draws, so going back makes at most a frame's worth, and what a label reads beyond its shape
    /// (Locking's lock, open and fading) is let go of on a switch without a word to Adornments, so a
    /// label kept would come back stale.
    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        kept = [:]
        leadAnswered = [:]
        leadMemo = [:]
        leadsToLookAt = []
        placeTabsAgain()
        tabsKept = []
        tabShapesPlaced = []
        rowShapesPlaced = []
        drawnTabRegion = nil
    }

    /// The canvas started or stopped drawing skeletons: zoomed out, a skeleton shows only its tab, so
    /// what's kept goes (the shape being edited makes its own again as it's drawn); zoomed in, the
    /// labels and faces of what's in view are made again as it's drawn, the tabs kept zoomed out with them.
    /// What's under a still pointer, a button come or gone, the select tool looks for again (Selection
    /// hears this too, first), and the layouts it reads answer at the new level whether this has heard it
    /// or not.
    func drawsSkeletonsDidChange(in editor: CanvasEditor) {
        kept = [:]
        placeTabsAgain()
    }
}

/// An adornment found under a point: its shape, which of its labels, and the part of the label the point is on.
struct AdornmentHit {
    let shape: ShapeID
    let adornment: ShownAdornment
    let isOverflow: Bool
    let part: AdornmentPartID?
}

/// The tabs placed for a region (`AdornmentState.tabs(in:)`): each shape's, from its top-left corner in view
/// points, `unit` world units a point (the same size on screen at every zoom), and the shapes that have one,
/// in paint order.
struct PlacedTabs {
    let tabs: [ShapeID: AdornmentLayout.Tab]
    let shapes: [ShapeID]
    let unit: CGFloat
}

/// What tabs were placed for: they're placed again when any of it changes.
struct TabsKey: Equatable {
    let region: CGRect
    let zoom: CGFloat
    let generation: Int
    let editing: ShapeID?
}

/// A shape's adornments, laid out: each label, with how wide it's laid out (its face's width), and
/// each one's face.
@MainActor
struct LaidOutAdornments {
    let shown: [ShownAdornment]
    let items: [AdornmentLayout.Item]
    let faces: [AdornmentStyle.Face]
    /// Each shown adornment's compact face, if its label has one (`AdornmentLabel.compact(_:)`): the
    /// layout says which of the two is drawn.
    let compactFaces: [AdornmentStyle.Face?]
    /// Each group member's "+N" face, the one that stands for it and those after it.
    let overflowFaces: [AdornmentStyle.Face?]
    /// For an adornment at a label's lead, each face it may take: the whole one, then the narrower ones, widest
    /// first (empty for any other).
    let leadLooks: [[(label: AdornmentLabel, face: AdornmentStyle.Face)]]
    /// Made for a shape drawn as a skeleton: only its tab, and not a placeholder's.
    let tabsOnly: Bool

    /// Some adornment is a tab.
    var hasTab: Bool { shown.contains { $0.id.placement == .onTopEdge } }

    /// The label and face drawn for adornment `index` in `slot`: its compact ones where the layout
    /// placed those, the "+N" chip's where it folded into one, the face of a label's lead that its room is the size of.
    func look(of index: Int, in slot: AdornmentLayout.Slot) -> (label: AdornmentLabel, face: AdornmentStyle.Face) {
        if let lead = slot.lead, leadLooks[index].indices.contains(lead.face) { return leadLooks[index][lead.face] }
        if slot.isOverflow, let face = overflowFaces[index], let label = shown[index].overflowLabel { return (label, face) }
        if slot.isCompact, let face = compactFaces[index], let label = shown[index].label.compactFace { return (label, face) }
        return (shown[index].label, faces[index])
    }
}

/// One adornment as a shape shows it: its label, which says something (text that isn't blank, or a
/// symbol), and the room its text needs besides itself (`lead`: a symbol before it, a number after it).
@MainActor
struct ShownAdornment {
    let id: AdornmentID
    let label: AdornmentLabel
    let isClickable: Bool
    let standsByTab: Bool
    /// Text, which gives way at the row's left end; otherwise a symbol's disc.
    let isText: Bool
    let lead: CGFloat
    /// The contribution it's one of several of (a group), and the "+N" that stands for it and the
    /// labels after it: nil for an adornment on its own.
    let group: Int?
    let overflowLabel: AdornmentLabel?

    /// A label that shows something (`AdornmentLabel.showsSomething`): the caller leaves the others
    /// out. `remaining` is how many of its group's labels there are from this one on.
    init(_ contribution: AdornmentContribution, label: AdornmentLabel, group: Int?, remaining: Int) {
        id = contribution.adornment
        self.label = label
        isClickable = contribution.click != nil
        standsByTab = contribution.standsByTab
        isText = label.text != nil
        // The layout leaves text the room it needs besides this: its symbol before it, and its number after it.
        lead = AdornmentStyle.lead(of: label, in: id.placement) + AdornmentStyle.countRoom(of: label, in: id.placement)
        self.group = group
        overflowLabel = group == nil ? nil : AdornmentLabel(AdornmentStyle.overflowPrefix + String(remaining))
    }

    func item(width: CGFloat, compactWidth: CGFloat?, overflowWidth: CGFloat?, parts: AdornmentLayout.PartsRoom?) -> AdornmentLayout.Item {
        // What follows a tab's title is no part of its width: the title is placed first, and they take the room there is beside it.
        AdornmentLayout.Item(id.placement, width: width - (parts?.total ?? 0), isText: isText, lead: lead, compact: compactWidth.map { .init(width: $0) },
                             group: group, overflowWidth: overflowWidth ?? 0, parts: parts, byTab: standsByTab)
    }

    /// Whether this, on `shape`, is `button` (the one hovered or pressed): the same label, or the
    /// group's "+N" chip, which its labels share.
    func isButton(_ button: AdornmentButton?, on shape: ShapeID, isOverflow: Bool = false) -> Bool {
        guard let button, button.adornment == id, button.shape == shape, button.isOverflow == isOverflow else { return false }
        return isOverflow || button.tag == label.tag
    }
}

// MARK: Parts

/// Each clickable adornment a shape shows, as a part of the shape (Selection's `ShapeParts`), listed in the
/// scope the adornment is registered in (its sugar lists them): its rect where it is laid out now, its title
/// its label's text (else the type's `partTitle`), and a press that is its click. One that shows for a
/// moment and fades (`ChipFade`) is left out, and so is any on a shape drawn as a skeleton (none shows).
@MainActor
enum AdornmentParts {
    static func isClickable<A: Adornment>(_: A.Type) -> Bool { A.self is any ClickableAdornment.Type }

    static func parts<A: Adornment>(of _: A.Type, on id: ShapeID, in editor: CanvasEditor) -> [ShapePart] {
        guard let clickable = A.self as? any ClickableAdornment.Type, editor.adornmentState != nil,
              editor.service(ChipFade.self)?.isShowing(A.self, on: id) != true else { return [] }
        let adornment = AdornmentID.of(A.self)
        return editor.adornmentFrames(of: id).filter { $0.adornment == adornment }.map { frame in
            let button = AdornmentButton(adornment, on: id, tag: frame.tag, isOverflow: frame.isOverflow)
            return ShapePart(id: button, title: frame.label.spokenName ?? frame.label.text ?? clickable.partTitle, role: clickable.partRole, rect: frame.rect) { editor in
                editor.adornmentState?.click(button)
            }
        }
    }
}
