import Adornments
import AppKit
import Canvas
import Connections
import ContextMenus
import LineRows
import Selection
import Titles

// Marking by hand: Mark as ▸ Added, Modified, Removed, and No Change, in the menu of the rows selected in a card, and of cards and
// arrows, one or many, each one Undo step. A row's is written as its line is (the sign typed at its start says the same); a card's and
// an arrow's is the property `diff`. What a marked card looks like as a whole is here too: its name's pill in the mark's color, with the
// sign where its kind's symbol is (its paper is its kind's to draw, `KitPaper`).

/// The three marks, and No Change after them, a line between.
enum MarkMenuGroup {}
extension MarkMenuGroup: MenuGroup {}
enum UnmarkMenuGroup {}
extension UnmarkMenuGroup: MenuGroup {
    static var order: Order<Self> { .after(MarkMenuGroup.self) }
}

extension CanvasEditor {
    /// Marks each of `ids` that takes a mark whole (a table, an API, a class, an endpoint standing alone, an arrow), on any board, or takes
    /// its mark off (nil), in one step, "Mark as Added" or "Clear Mark". A read-only one stays as it is and shakes. Whether any changed.
    @discardableResult
    public func mark(_ ids: [ShapeID], as diff: Diff?) -> Bool {
        let wanted = ids.filter { id in shape(inFile: id).map { registry.takesMark($0.kind) && $0.diff != diff } ?? false }
        guard !wanted.isEmpty else { return false }
        transact(DiffStyle.step(diff)) { transaction in
            for id in wanted { transaction.update(inFile: id) { $0.diff = diff } }
        }
        guard wanted.contains(where: { shape(inFile: $0)?.diff == diff }) else { return false }
        announce(DiffStyle.step(diff))
        return true
    }

    /// Those of `ids`, on the board shown, that Mark as ▸ is about: what takes a mark whole, but an arrow whose mark is its row's or its
    /// card's, which is marked there.
    public func markable(_ ids: [ShapeID]) -> [ShapeID] {
        ids.filter { id in
            guard let record = document[id], registry.takesMark(record.kind) else { return false }
            return record.diff != nil || !registry.isConnection(record.kind) || service(ArrowMarks.self)?.mark(of: record) == nil
        }
    }

    /// Marks rows `rows` of a card on the board shown, or takes their marks off, in one step, written as their lines are: the card made as
    /// wide as they read, room made below it for what a modified one was, VoiceOver told; a read-only card refuses it, and shakes.
    /// Whether any changed.
    @discardableResult
    public func markRows(_ rows: [PartID], of id: ShapeID, as diff: Diff?) -> Bool {
        guard let record = document[id], let model = DiffCards.lines(of: record, in: self) else { return false }
        return model.mark(Set(rows), of: id, as: diff, in: self)
    }
}

/// The kit's cards, each by its lines: what marks its rows, and applies or discards what they say.
@MainActor
enum DiffCards {
    static func lines(of record: AnyShapeRecord, in editor: CanvasEditor) -> (any DiffedLines)? {
        switch record.kind {
        case CodeClass.kind: ClassLines()
        case TypeCard.kind: TypeCardLines()
        case API.kind: APILines()
        case DatabaseTable.kind: TableLines(table: record.id, keys: editor.service(KeyIndex.self))
        case StandaloneEndpoint.kind: EndpointLines()
        default: nil
        }
    }
}

extension DiffedLines {
    /// The rows of a card, as it stands; none for a shape of another kind.
    func rows(of record: AnyShapeRecord?) -> [Row] { record?.typed(as: Props.self).map { rows(of: $0.props) } ?? [] }

    fileprivate func mark(_ wanted: Set<PartID>, of shape: ShapeID, as diff: Diff?, in editor: CanvasEditor) -> Bool {
        let changes = rows(of: editor.document[shape]).filter { wanted.contains(id(of: $0)) && $0.diff != diff }.map { LineChange.change(from: $0, to: $0.marked(diff)) }
        return !changes.isEmpty && write(changes, to: shape, in: editor)
    }

    /// The marks of those rows, in order.
    fileprivate func marks(_ wanted: Set<PartID>, of record: AnyShapeRecord) -> [Diff?] {
        rows(of: record).filter { wanted.contains(id(of: $0)) }.map(\.diff)
    }
}

/// What a menu marks.
@MainActor
enum Marking {
    /// Rows of the one card selected, or whole shapes.
    enum Target {
        case rows(ShapeID, [PartID])
        case shapes([ShapeID])

        var isRows: Bool { if case .rows = self { true } else { false } }
    }

    /// What a menu for `subject` is about, and the marks it has now: the rows selected as items of its one shape, a closed header's hidden
    /// ones with it; else those of its shapes that take a mark. Nil where nothing does.
    static func target(of subject: MenuSubject) -> (target: Target, marks: [Diff?])? {
        let editor = subject.editor
        // An endpoint standing alone, its row selected or not, is marked whole.
        if subject.shapes.count == 1, let id = subject.shapes.first, let selection = editor.selectedItems, selection.shape == id, editor.document[id]?.kind != StandaloneEndpoint.kind {
            let rows = selection.acting.compactMap { $0.base as? PartID }
            guard let record = editor.document[id], let marks = DiffCards.lines(of: record, in: editor)?.marks(Set(rows), of: record), !marks.isEmpty else { return nil }
            return (.rows(id, rows), marks)
        }
        let shapes = editor.markable(subject.shapes)
        return shapes.isEmpty ? nil : (.shapes(shapes), shapes.map { editor.document[$0]?.diff })
    }

    static func mark(_ target: Target, as diff: Diff?, in editor: CanvasEditor) {
        switch target {
        case .rows(let shape, let rows): editor.markRows(rows, of: shape, as: diff)
        case .shapes(let ids): editor.mark(ids, as: diff)
        }
    }

    /// Mark as ▸ for `subject` in `group`, where what it marks is rows (`ofRows`) or isn't: the mark they all have checked.
    static func menu(for subject: MenuSubject, in group: any MenuGroup.Type, ofRows: Bool) -> Submenu<MenuSubject>? {
        guard let (target, marks) = target(of: subject), target.isRows == ofRows else { return nil }
        let agreed: Diff?? = marks.allSatisfy { $0 == marks[0] } ? .some(marks[0]) : nil
        return Submenu(DiffStyle.menu, in: group, id: "mark-as") {
            for diff in [Diff.added, .modified, .removed] {
                MenuItem(diff.schemaTitle, in: MarkMenuGroup.self, id: diff.rawValue, isChecked: { _ in agreed == .some(diff) }, stepName: DiffStyle.step(diff)) { _, editor in
                    mark(target, as: diff, in: editor)
                }
            }
            MenuItem(DiffStyle.unmarkedItem, in: UnmarkMenuGroup.self, id: "no-change", isChecked: { _ in agreed == .some(nil) }, stepName: DiffStyle.step(nil)) { _, editor in
                mark(target, as: nil, in: editor)
            }
        }
    }
}

extension PluginRegistrar {
    /// What is to become of the kit's cards and of arrows: the property, the menus that set it, how a marked card and an arrow at what's
    /// marked look, and what VoiceOver says of either. The menus go with the kit; the rest never does.
    mutating func marks() {
        declare(DiffProperty.self)
        service { ArrowMarks(editor: $0) }
        connectionSign(ArrowMarks.sign(of:in:))
        // Whatever draws a connection holds its channel: every one of them can be marked.
        forShapes(holding: ChannelProperty.self) { $0.optIn(to: DiffProperty.self) }
        forShapes(holding: DiffProperty.self) { marked in
            marked.titlePillLook { record, _ in DiffStyle.pill(record.diff) }
            marked.accessibility { record, editor in
                guard editor.registry.isConnection(record.kind) else { return record.diff.map { AccessibleTraits(states: [$0.rawValue]) } }
                let bundled = editor.shapeContext.layoutInput(ConnectionBundle.input, of: record)?.bundled ?? []
                return editor.service(ArrowMarks.self)?.mark(of: record, bundled: bundled).map { AccessibleTraits(states: [$0.rawValue]) }
            }
        }
        contextMenuForCanvas {
            MenuItems(in: RowsMenuGroup.self, id: "mark-rows") { subject in
                if let menu = Marking.menu(for: subject, in: RowsMenuGroup.self, ofRows: true) { menu }
            }
            MenuItems(in: StateMenuGroup.self, id: "mark") { subject in
                if let menu = Marking.menu(for: subject, in: StateMenuGroup.self, ofRows: false) { menu }
            }
        }
    }
}

extension DiffStyle {
    /// A marked card's name: the sign in its kind's symbol's place, the pill in the mark's color. Nil for none.
    static func pill(_ diff: Diff?) -> TitlePillLook? { diff.map { TitlePillLook(symbol: symbol($0), tint: tint($0)) } }
}
