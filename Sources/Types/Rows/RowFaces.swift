import AppKit
import Canvas
import CanvasRPC
import ContextMenus
import CoreGraphics
import Formulas
import LanguageModels
import Mentions
import Selection

// Clicks on rows: the parts of a row that answer a click without taking the note's press (Selection's faces),
// on the canvas and, while the words are edited, through the rows view over them. Nothing in a type's rows is
// edited: a row with `›` opens its card to be read, a `Choice` lists its options, a failed read offers Retry or
// Settings…. On a note that is one a click on a value acts at once, even on a note that is not selected: it
// begins the note's editing session in that row, ticks the box, pops the choice's menu or opens the card; a
// click on a name only selects the note. Anywhere else a press is the note's: it selects, edits its words, moves.

/// A part of a row under a point.
struct RowFace: Hashable, Sendable {
    enum Part: Hashable, Sendable {
        /// A row with `›`, or a fold: its read-only card.
        case more
        /// A `Choice` or `Choices` row: its options, listed.
        case options
        /// The failed read's `Retry`, and `Settings…`.
        case retry, settings
        /// A note that is one: a field's name, which only selects the note (a double-click edits its words).
        case name
        /// A note that is one: the value of a row, which acts by what the row holds (`RowClass`).
        case value
        /// A note that is one: a pill of a relation row, which goes to its note while it is live, else to the pill its arrow ends on.
        case pill(ShapeID)
        /// A type's note: a relation row, which goes to its relationship type.
        case relationType(ShapeID)
        /// A note that is one: the `›` that ends a relation row that holds a relationship, which opens the card of its relationships.
        case chevron
    }

    let shape: ShapeID
    /// The row's place in the rows as drawn.
    let row: Int
    let part: Part
    /// Where it was found, world units.
    let at: CGPoint
}

/// What a click on a type's row pops up.
@MainActor
enum RowMenus {
    /// The options of a `Choice` or `Choices` row, in the schema's order, each there to be read: none can be
    /// chosen. Nil for a kind that has none.
    static func options(of kind: FieldKind) -> NSMenu? {
        let options: [FieldOption]
        switch kind {
        case .plain(.choice(let choices)), .choices(let choices): options = choices
        default: return nil
        }
        guard !options.isEmpty else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for option in options {
            let item = NSMenuItem(title: option.label, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        return menu
    }
}

extension RowMenus {
    /// The menu of a choice: the options in the schema's order, a check by the one stored, a separator, and None
    /// last. A pick hands over the option's value, None nil (the field is cleared).
    static func choice(options: [FieldOption], current: JSONValue?, pick: @escaping @MainActor (JSONValue?) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, ticked: Bool, _ run: @escaping @MainActor () -> Void) {
            let item = NSMenuItem(title: title, run: run)
            item.state = ticked ? .on : .off
            menu.addItem(item)
        }
        for option in options { add(option.label, ticked: option.value == current) { pick(option.value) } }
        menu.addItem(.separator())
        add(FieldWords.none, ticked: false) { pick(nil) }
        return menu
    }
}

extension RowBook {
    /// Where a failed read's action words are (`Retry`, `Settings…`), world units: in the only row, or in the one at
    /// the foot of a type's rows; nil with none. For tests and the gallery.
    public func actionRect(of id: ShapeID) -> CGRect? {
        guard let record = editor?.document[id], let subject = subject(of: record), subject.isType, let block = rowsRect(of: record) else { return nil }
        let template = template(subject)
        guard case let (reason, action?, row)? = failure(of: record, template: template) else { return nil }
        let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
        return FailureLayout(reason, action: action, in: geometry.rect(row)).actionRect
    }

    /// The failed read a type's note shows and the row it is in: its spot's only row, or the one past its rows.
    private func failure(of record: AnyShapeRecord, template: RowTemplate) -> (String, RowSpot.Action?, Int)? {
        switch spot(of: record, template: template) {
        case .failed(let reason, let action)?: return (reason, action, 0)
        case .rows?:
            guard case .failed(let reason, let action)? = footFailure(of: record.id) else { return nil }
            return (reason, action, template.items.count)
        default: return nil
        }
    }

    /// The part of a row at a world point on the shape, nil off every part and for a shape with no rows to
    /// click: a type's note not showing rows or an action has nothing, and a note that is one has a name or a
    /// value in each row it has. Asked as the pointer moves over a shape, so it costs the lookups the render
    /// pays and no more: the shape's kept rows are all it reads.
    func face(at point: CGPoint, on record: AnyShapeRecord) -> RowFace? {
        guard kinds.contains(record.kind), editor?.editingShapeID != record.id, let block = rowsRect(of: record), block.contains(point) else { return nil }
        if record[TypeSchemaProperty.self] != nil { return part(at: point, on: record, in: block) }
        return valuePart(at: point, on: record)
    }

    /// The same for the rows view over a shape being edited: no test of the edit.
    func editedFace(at point: CGPoint, on id: ShapeID) -> RowFace? {
        guard let record = editor?.document[id], record[TypeSchemaProperty.self] != nil, kinds.contains(record.kind),
              let block = rowsRect(of: record), block.contains(point) else { return nil }
        return part(at: point, on: record, in: block)
    }

    /// A row of a note that is one: its value if the point is on the part of the row that answers a press (a
    /// box, a gone type's chip: only the thing itself), else its name. A row that takes the focus and does
    /// nothing has no value to click: a click there is the note's.
    private func valuePart(at point: CGPoint, on record: AnyShapeRecord) -> RowFace? {
        guard let edited = editedRows(for: record) else { return nil }
        let local = CGPoint(x: point.x - edited.block.minX, y: point.y - edited.block.minY)
        guard let hit = target(at: local, in: edited) else { return nil }
        // What stands over a formula's answer, struck out, and the name of a value of the shape's own are written where they stand
        // (`FormulaPlaces`): a press there is not the row's.
        if hit.onValue, let box = coveredPlace(of: edited.shown.rows[hit.row])?.box, box.contains(local) { return nil }
        if !hit.onValue, edited.field(hit.row)?.isOwn == true { return nil }
        // A pill among a value's words is Mentions', as one among the note's is: a click edits from it, a double-click goes where it does.
        if hit.onValue, case .mentioning = edited.shown.rows[hit.row].content, editor?.mentionPills(of: record.id).contains(where: { $0.contains(point) }) == true { return nil }
        if hit.onValue, let pointed = pill(at: local, row: hit.row, in: edited) { return RowFace(shape: record.id, row: hit.row, part: .pill(pointed), at: point) }
        if hit.onValue, isChevron(local, row: hit.row, in: edited) { return RowFace(shape: record.id, row: hit.row, part: .chevron, at: point) }
        if hit.onValue { return [.still, .answer].contains(edited.classes[hit.row]) ? nil : RowFace(shape: record.id, row: hit.row, part: .value, at: point) }
        return RowFace(shape: record.id, row: hit.row, part: .name, at: point)
    }

    /// Where the pill of a relation row under a point in the block's coordinates goes: its note while it is live, else the
    /// pill its arrow ends on; nil off every pill, and for a dashed one whose arrow ends on no pill.
    func pill(at local: CGPoint, row: Int, in edited: EditedRows) -> ShapeID? {
        let shown = edited.shown.rows[row]
        guard case .related(let pills, _) = shown.content, shown.valueRect.contains(local) else { return nil }
        let x = local.x - shown.valueRect.minX
        return pills.first { x >= $0.x && x <= $0.x + $0.width }?.destination
    }

    private func part(at point: CGPoint, on record: AnyShapeRecord, in block: CGRect) -> RowFace? {
        guard let subject = subject(of: record), subject.isType else { return nil }
        let template = template(subject)
        guard let spot = spot(of: record, template: template) else { return nil }
        let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
        let id = record.id
        switch spot {
        case .failed(let reason, let action?):
            guard let words = FailureLayout(reason, action: action, in: geometry.rect(0)).actionRect, words.contains(point) else { return nil }
            return RowFace(shape: id, row: 0, part: action == .retry ? .retry : .settings, at: point)
        case .rows:
            // Nil on the dashed line and above the first row.
            guard let row = geometry.row(at: point.y) else { return nil }
            if row == template.items.count, case .failed(let reason, let action?)? = footFailure(of: id) {
                guard let words = FailureLayout(reason, action: action, in: geometry.rect(row)).actionRect, words.contains(point) else { return nil }
                return RowFace(shape: id, row: row, part: action == .retry ? .retry : .settings, at: point)
            }
            guard template.items.indices.contains(row) else { return nil }
            switch template.items[row] {
            case .fold:
                return RowFace(shape: id, row: row, part: .more, at: point)
            case .field(let field):
                // A formula stands where the kind would, and a click on it is the note's.
                if field.formula != nil { return nil }
                if field.opensOnType { return RowFace(shape: id, row: row, part: .more, at: point) }
                if field.kind.hasOptions, geometry.valueRect(row).contains(point) { return RowFace(shape: id, row: row, part: .options, at: point) }
                return nil
            case .relation(let relation):
                // A type's relation row goes to its relationship type, wherever in the row the click is.
                return RowFace(shape: id, row: row, part: .relationType(relation.row.key.type), at: point)
            }
        default:
            return nil
        }
    }

    /// What a click on a part does. A type's rows are never edited, so a locked type changes nothing here but
    /// Retry, which would write the schema: that shakes it, and Settings… opens whatever the lock.
    func perform(_ face: RowFace) {
        switch face.part {
        case .name: return
        case .value: performValue(face)
        // Going to the note changes nothing in this one, so a read-only note goes too.
        case .pill(let target): editor?.mentions?.follow(target)
        // Going to the relationship type changes nothing in this note either.
        case .relationType(let type): editor?.goTo([type])
        case .chevron: performChevron(face)
        default: performOnType(face)
        }
    }

    /// A click on a value of a note that is one acts at once. A typed value, a row with more in it and the
    /// fold begin the note's editing session (the row's field has the caret there, a card is asked for on the
    /// session's next turn); a read-only note refuses, which shakes it, but a card opens to be read, and no
    /// shake: reading is no try. The box writes, the choice pops its menu, and a row that reads `edited as
    /// JSON in the panel` asks for the panel and begins nothing.
    private func performValue(_ face: RowFace) {
        guard let editor, let record = editor.document[face.shape], let edited = editedRows(for: record), edited.classes.indices.contains(face.row) else { return }
        let id = face.shape, row = face.row
        func card() { openCard(valuesCardRequest(row: row, of: edited, closed: {}, tabbedOut: { _ in })) }
        switch edited.classes[row] {
        case .typed:
            editor.beginEditing(id, at: face.at)
        case .more, .fold:
            if editor.isReadOnly(id) { card() } else { editor.beginEditing(id, at: face.at) }
        case .json:
            card()
        case .box:
            if let key = edited.shown.rows[row].path?.field { toggle(key, of: id) }
        case .choice:
            if editor.isReadOnly(id) { editor.refuseChanges(to: [id]) } else { popChoiceMenu(row: row, of: edited) }
        case .relation:
            // The session begins in the row and its list opens a turn later (`RowsView.begin`).
            if editor.isReadOnly(id) { editor.refuseChanges(to: [id]) } else { editor.beginEditing(id, at: face.at) }
        case .still, .answer:
            break
        }
    }

    /// A click on the `›` of a relation row: its card. A read-only note opens it to be read; any other begins the session in the
    /// row and the card is asked for on its next turn (`RowsView.begin`).
    private func performChevron(_ face: RowFace) {
        guard let editor, let record = editor.document[face.shape], let edited = editedRows(for: record), edited.classes.indices.contains(face.row) else { return }
        if editor.isReadOnly(face.shape) {
            openCard(valuesCardRequest(row: face.row, of: edited, closed: {}, tabbedOut: { _ in }))
        } else {
            editor.beginEditing(face.shape, at: face.at)
        }
    }

    private func performOnType(_ face: RowFace) {
        guard let editor, let record = editor.document[face.shape], let subject = subject(of: record), subject.isType else { return }
        switch face.part {
        case .settings:
            _ = AnthropicSettingsView.showSettings()
        case .retry:
            if editor.isReadOnly(face.shape) { editor.refuseChanges(to: [face.shape]) } else { editor.typeSync?.retry(face.shape) }
        case .more:
            guard let request = cardRequest(for: face, subject: subject, record: record) else { return }
            openCard(request)
        case .options:
            let template = template(subject)
            guard template.items.indices.contains(face.row), case .field(let field) = template.items[face.row],
                  let block = rowsRect(of: record), let menu = RowMenus.options(of: field.kind) else { return }
            let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
            editor.popUpMenu(menu, below: geometry.valueRect(face.row))
        case .name, .value, .pill, .relationType, .chevron:
            break
        }
    }

    /// The read-only card of a row: the row's field, or a fold's rows.
    private func cardRequest(for face: RowFace, subject: RowSubject, record: AnyShapeRecord) -> FieldCardRequest? {
        let template = template(subject)
        guard template.items.indices.contains(face.row), let block = rowsRect(of: record) else { return nil }
        let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
        let id = face.shape
        let target: FieldCardRequest.Target, folded: [Resolved.Field], isMore: Bool
        let path: FieldPath?
        switch template.items[face.row] {
        case .field(let field):
            (target, folded, isMore, path) = (.field(field.path), [], false, field.path)
        case .fold(let fold):
            (target, folded, isMore, path) = (.fold, fold.folded, fold.isMore, nil)
        case .relation:
            // A relation row goes to its type and opens no card (only a face of `.more` asks for one).
            return nil
        }
        // Where the row is now: its place among the rows as drawn, asked while the card is open; nil once it
        // is gone (the card closes).
        let now: @MainActor () -> CGRect? = { [weak self] in
            self?.rows(of: id).first { row in
                if let path { return row.path == path }
                return row.isFold && (row.content == .fold("")) == isMore
            }?.rect
        }
        return FieldCardRequest(shape: id, target: target, mode: .kinds, isReadOnly: true, rowRect: geometry.rect(face.row), folded: folded,
                                rowRectNow: now, closed: {}, tabbedOut: { _ in })
    }

    /// Asks the field cards to open a row's card: the one door the faces and the rows view use.
    @discardableResult
    public func openCard(_ request: FieldCardRequest) -> Bool {
        #if DEBUG
        opened.append(request)
        #endif
        return editor?.fieldCards?.open(request) ?? false
    }
}

// MARK: The keys

/// A row's part as ⌥Tab reaches it: the row and what in it a click acts on (`RowFace.Part`).
struct RowPartID: Hashable, Sendable {
    let row: Int
    let part: RowFace.Part
}

extension RowBook {
    /// The parts of a shape's rows that a click acts on, as ⌥Tab reaches them (Selection's `ShapeParts`): of a note whose
    /// rows are never edited into, a type's own note and a read-only note that is one. Each part's press is the click's
    /// (`perform`), so a row with more in it opens its card to be read, a choice lists its options, a relation row goes to its
    /// relationship type, a pill to its note, Retry reads again. A note that can be edited lists none: Return edits it and Tab
    /// walks its rows. None while the shape is edited or drawn as a skeleton, where no row is drawn. Titled by the rows' names.
    func parts(of record: AnyShapeRecord) -> [ShapePart] {
        guard let editor, kinds.contains(record.kind), editor.editingShapeID != record.id, !editor.drawsSkeleton(of: record.id),
              let block = rowsRect(of: record) else { return [] }
        if record[TypeSchemaProperty.self] != nil { return typeParts(of: record, in: block) }
        return editor.isReadOnly(record.id) ? readOnlyParts(of: record) : []
    }

    private func part(_ face: RowFace, _ title: String, _ role: PartRole, _ rect: CGRect) -> ShapePart {
        ShapePart(id: RowPartID(row: face.row, part: face.part), title: title, role: role, rect: rect) { editor in editor.rowBook?.perform(face) }
    }

    /// A type's note: each row with `›` and each fold (its card), each choice (its options), each formula and how many say something over
    /// it, each relation row (its type), and the failed read's Retry or Settings…, top to bottom.
    private func typeParts(of record: AnyShapeRecord, in block: CGRect) -> [ShapePart] {
        guard let subject = subject(of: record), subject.isType else { return [] }
        let template = template(subject)
        guard let spot = spot(of: record, template: template) else { return [] }
        let geometry = RowGeometry(block: block, hasLead: hasLead(record), template: template)
        let id = record.id, stops = formulaStops(of: record, subject: subject, in: block)
        func action(_ reason: String, _ action: RowSpot.Action, row: Int) -> ShapePart? {
            guard let words = FailureLayout(reason, action: action, in: geometry.rect(row)).actionRect else { return nil }
            let face = RowFace(shape: id, row: row, part: action == .retry ? .retry : .settings, at: CGPoint(x: words.midX, y: words.midY))
            return part(face, action == .retry ? FieldWords.retry : FieldWords.settings, .button, words)
        }
        switch spot {
        case .failed(let reason, let kind?):
            return action(reason, kind, row: 0).map { [$0] } ?? []
        case .rows:
            var parts: [ShapePart] = []
            for (row, item) in template.items.enumerated() {
                let rect = geometry.rect(row), middle = CGPoint(x: rect.midX, y: rect.midY)
                switch item {
                case .fold(let fold):
                    parts.append(part(RowFace(shape: id, row: row, part: .more, at: middle), fold.name, .button, rect))
                case .field(let field) where field.formula != nil:
                    for stop in stops where stop.cell.slot == field.slot {
                        parts.append(answerPart(stop.cell, title: stop.title, rect: stop.rect.offsetBy(dx: block.minX, dy: block.minY)))
                    }
                case .field(let field) where field.opensOnType:
                    parts.append(part(RowFace(shape: id, row: row, part: .more, at: middle), field.name, .button, rect))
                case .field(let field) where field.kind.hasOptions:
                    let value = geometry.valueRect(row)
                    parts.append(part(RowFace(shape: id, row: row, part: .options, at: CGPoint(x: value.midX, y: value.midY)), field.name, .menuButton, value))
                case .relation(let relation):
                    parts.append(part(RowFace(shape: id, row: row, part: .relationType(relation.row.key.type), at: middle), relation.name, .link, rect))
                case .field:
                    break
                }
            }
            if case .failed(let reason, let kind?)? = footFailure(of: id), let foot = action(reason, kind, row: template.items.count) {
                parts.append(foot)
            }
            return parts
        default:
            return []
        }
    }

    /// A read-only note that is one: what a click on it does without editing it: a row with more in it, the fold and a row
    /// edited as JSON open their card to be read, and a relation row's pills go to their notes and its `›` opens its card.
    private func readOnlyParts(of record: AnyShapeRecord) -> [ShapePart] {
        guard let edited = editedRows(for: record) else { return [] }
        let origin = edited.block.origin, id = record.id
        var parts: [ShapePart] = []
        for (row, shown) in edited.shown.rows.enumerated() {
            func world(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: origin.x, dy: origin.y) }
            func face(_ part: RowFace.Part, _ rect: CGRect) -> RowFace { RowFace(shape: id, row: row, part: part, at: CGPoint(x: rect.midX, y: rect.midY)) }
            switch edited.classes[row] {
            case .more, .fold, .json:
                let rect = world(shown.valueRect.isEmpty ? shown.rect : shown.valueRect)
                parts.append(part(face(.value, rect), shown.name, .button, rect))
            case .answer:
                if let key = shown.path?.field, let title = spoken(shown), let rect = place(of: shown).map(world) {
                    parts.append(answerPart(FormulaCell(id, key), title: title, rect: rect))
                }
            case .relation:
                for pill in shown.pills {
                    guard let destination = pill.destination else { continue }
                    let rect = world(pillRect(pill, in: shown))
                    parts.append(part(face(.pill(destination), rect), pill.label, .link, rect))
                }
                if let chevron = chevronRect(of: shown).map(world) {
                    parts.append(part(face(.chevron, chevron), shown.name, .button, chevron))
                }
            case .typed, .box, .choice, .still:
                break
            }
        }
        return parts
    }

    /// A part that is a value a formula works out, a formula, or how many say something over one. It is pressed as the light says
    /// (`formulaLight.press`), and where that has nothing to do, opened to be written over. It lights what the formula read (whoever lights
    /// it looks at the part with the focus), and ← and → go over the names it reads.
    func answerPart(_ cell: FormulaCell, title: String, rect: CGRect) -> ShapePart {
        ShapePart(id: cell, title: title, role: .button, rect: rect, press: { editor in
            guard let light = editor.formulaLight, !light.press(cell) else { return }
            editor.openPart(cell)
        }, adjust: { editor, step in
            switch step.adjacentDirection {
            case .left: editor.formulaLight?.step(by: -1) ?? false
            case .right: editor.formulaLight?.step(by: 1) ?? false
            default: false
            }
        })
    }
}

extension CanvasEditor {
    /// Opens a value that is a part of its shape where it stands, to be written over; what a property shows (the dot of a color) opens as the
    /// formula that gave it. Left with Tab, the keyboard goes on to the shape's next part.
    public func openPart(_ cell: FormulaCell) {
        let isFormula = cell.content == .formula || !SchemaDirectives.isField(cell.slot)
        _ = formulaLight?.open(FormulaOpening(cell, part: isFormula ? .formula : .value, closed: { [weak self] close in
            if case .tabbed(let back) = close { self?.focusAdjacentPart(back ? .previous : .next) }
        }))
    }
}

extension CanvasCommand {
    /// Retry: a type's last read of its words failed and may go now; read again.
    public static let retryTypeSync: CanvasCommand = "retryTypeSync"
}

extension CommandSubject {
    /// The types the command is for whose last read failed and may be tried again, and can change.
    fileprivate var retriable: [ShapeID] {
        shapes.filter { id in
            guard case .failed(let failure)? = editor.typeSync?.status(of: id), failure.remedy == .retry else { return false }
            return !editor.isReadOnly(id)
        }
    }
}

/// Retry, the failed read's action: a command, so the selection's menu has it (the Shape menu) beside the row's words and the
/// panel's button, which run the same retry.
@MainActor
func registerRetryCommand(into registrar: inout PluginRegistrar) {
    registrar.command(.retryTypeSync, title: FieldWords.retry, runs: .betweenPresses, isEnabled: { !$0.retriable.isEmpty }) { subject in
        for id in subject.retriable { subject.editor.typeSync?.retry(id) }
    }
    registrar.forShapes(holding: TypeSchemaProperty.self) { typeKinds in
        typeKinds.contextMenuForCanvas { MenuItem(command: .retryTypeSync) }
    }
}

extension FieldKind {
    /// A `Choice` or `Choices` row: a click on its value lists the options.
    var hasOptions: Bool {
        switch self {
        case .plain(.choice), .choices: true
        default: false
        }
    }
}

@MainActor
func registerRowFaces(into registrar: inout PluginRegistrar) {
    // The same, by keys: a type's note's rows and a read-only note's are parts of the shape (⌥Tab).
    registrar.forShapes(holding: TypeSchemaProperty.self) { typeKinds in
        typeKinds.shapeParts(named: "RowFace") { editor, shape in
            shape[TypeSchemaProperty.self] == nil ? [] : editor.rowBook?.parts(of: shape) ?? []
        }
    }
    registrar.forShapes(holding: IsAProperty.self) { typeable in
        typeable.shapeParts(named: "RowFace") { editor, shape in
            shape[TypeSchemaProperty.self] != nil ? [] : editor.rowBook?.parts(of: shape) ?? []
        }
    }
    registrar.shapeFaces(at: { editor, shape, point in editor.rowBook?.face(at: point, on: shape) },
                         click: { face, editor in editor.rowBook?.perform(face) },
                         // Without it the second press of a fast pair would open the note for editing.
                         doubleClick: { face, editor in
                             switch face.part {
                             case .more, .options, .value, .pill, .relationType, .chevron: editor.rowBook?.perform(face)
                             // A name only selects; its second press edits the words, as one on the note does.
                             case .name: editor.open(face.shape, at: face.at, clickCount: 2)
                             case .retry, .settings: break
                             }
                         },
                         // The pointer over a live pill hovers the note it points at, as a mention's pill does.
                         hovering: { face, editor in
                             if case .pill(let target) = face.part, editor.document[target] != nil { target } else { nil }
                         })
}
