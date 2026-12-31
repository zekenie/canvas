import AppKit
import Canvas
import CanvasRPC
import Formulas
import Geometry
import Selection
import Titles
import Types

/// Writing a value, a formula or a name where it stands (`editor.inPlaceWriting`): the field, one white box laid over the words, that
/// every surface that shows values opens through `editor.formulaLight.open(_:)`; the line that gives a shape its next value; and the
/// lists by it.
///
/// **A formula** is worded for the shape or its type, and written as you type once it reads (a slip is kept beside the formula before
/// it, as a draft), so the board's answers follow. **A value** typed over an answer is the shape's own, and the formula under it
/// stays. Both are written in the one undo step the card holds. **The next value** is a name, then a value or a formula, or on a type a
/// field's name and its kind; it is added at Return, and the field goes on to the line after it. However the field closes, what was typed
/// in it is kept (`takeIn(_:)`).
@MainActor
public final class InPlaceWriting {
    unowned let editor: CanvasEditor
    let light: FormulaLight?
    private(set) var session: WritingSession?
    /// The field is writing the file: what is heard of it is no change of somebody else's.
    private var isWritingFile = false
    private var changed = false
    /// The functions a formula may call, which the registry settles.
    private(set) lazy var functionTable = FormulaFunctionTable(registry: editor.registry)
    /// The shape the pointer was last on, whose line that stands off it the pointer may be on.
    var lastHovered: ShapeID?
    /// The shapes the line for the next value was last drawn for (`newLineCandidates`): the pointer moving goes by it.
    var drawnNewLines: [ShapeID] = []
    /// The most main-thread CPU time a list took to make since the field opened, in nanoseconds: what is read of the board and the rows made
    /// of it, never what the engine works out for them.
    public internal(set) var listingCost: UInt64 = 0

    init(editor: CanvasEditor) {
        self.editor = editor
        light = editor.formulaLight
        light?.opens = { [weak self] opening in self?.open(opening) ?? false }
        editor.formulas?.onChange { [weak self] change in self?.answersDidLand(change) }
        watchPointer()
    }

    /// The cell a field is open over, if one is.
    public var cell: FormulaCell? { session?.opening.cell }

    /// Whether a field is open.
    public var isWriting: Bool { session != nil }

    /// What is listed by the field now, each row as `words` or `words | about`, and the row that is lit.
    public var listed: [String] {
        session?.view.list?.rows.map { ([$0.words, $0.about, $0.dot?.name ?? "", $0.hint ?? ""].filter { !$0.isEmpty }).joined(separator: " | ") } ?? []
    }
    public var litRow: Int? { session?.view.list?.lit }

    /// What the formula in the field comes to, said at its right.
    public var answer: String { session?.view.answer ?? "" }

    // MARK: What is there

    var book: FieldBook? { editor.fieldBook }
    var writer: FieldWriter? { editor.fieldWriter }
    var definer: FieldDefiner? { editor.fieldDefiner }
    var index: FormulaIndex? { editor.formulas }

    /// The names the formula of a session is read by: its type's, or its shape's.
    func names(for session: WritingSession) -> FormulaNamesKey? {
        if let giver = session.giver { return FormulaNamesKey([giver]) }
        return editor.shape(inFile: session.shape).flatMap { index?.key(of: $0) }
    }

    /// What a value is called, as its row says it; a property's slot (`$color`) by its caption.
    func words(of slot: String, on shape: ShapeID) -> String {
        if let property = index?.caption(of: slot, on: editor.shape(inFile: shape)) { return property }
        let field = editor.shape(inFile: shape).flatMap { record in book?.all(of: record).first { $0.field.name == slot } }
        return field.map { FieldName.words(of: $0.field) } ?? FieldName.words(ofKey: slot)
    }

    func title(of shape: ShapeID) -> String {
        editor.shape(inFile: shape).flatMap { editor.registry.title(of: $0) } ?? ""
    }

    // MARK: Opening

    /// Opens what stands in a cell. False where nothing comes of it: the shape can't change, or has no such value.
    func open(_ opening: FormulaOpening, isWholeLine: Bool = false) -> Bool {
        finish(.left)
        listingCost = 0
        let cell = opening.cell
        guard let record = editor.shape(inFile: cell.shape),
              editor.registry.properties(for: record.kind).contains(FieldValuesProperty.key) || record[TypeSchemaProperty.self] != nil
              || cell.content == .value && editor.writesSlot(cell.slot, of: record) else { return false }
        if editor.isReadOnly(inFile: cell.shape) {
            editor.refuseChanges(to: [cell.shape])
            return false
        }
        switch cell.content {
        case .value: return SchemaDirectives.isField(cell.slot) ? openValue(opening, record) : openFormula(opening, record)
        case .formula: return openFormula(opening, record)
        case .name: return openName(opening, record)
        case .new: return openNew(opening, record, isWholeLine: isWholeLine)
        case .covered: return useTypesFormula(opening)
        case .overs: return openOvers(opening, record)
        case .field: return false
        }
    }

    /// Where the words of a cell are: its place, else the rect it was opened over.
    func standing(of opening: FormulaOpening) -> WritingSession.Standing? {
        let place = editor.formulaPlace(for: opening.cell)
        if let rect = opening.rect {
            let corner = editor.frame(inFile: opening.cell.shape)?.origin
            return WritingSession.Standing(anchor: rect, wordsSize: place?.wordsSize ?? 14, wordsInset: 0, offset: corner.map { CGPoint(x: rect.minX - $0.x, y: rect.minY - $0.y) })
        }
        return place.map { WritingSession.Standing(anchor: $0.rect, wordsSize: $0.wordsSize, wordsInset: $0.wordsInset) }
    }

    /// Shows the field over the words it changes, with the keyboard in `focus`. False where no card shows there.
    func present(_ session: WritingSession, focus: NSView?) -> Bool {
        self.session = session
        fit(session)
        let card = CanvasCard(id: session.card, about: session.shape, anchor: session.anchor,
                              placement: { [weak self, weak session] in
                                  guard let self, let session else { return .under }
                                  fit(session)
                                  return placement(of: session)
                              }(),
                              view: session.view, firstResponder: focus, stepName: session.stepName, adoptsPress: true,
                              size: { [weak session] room in session?.view.size(in: room) ?? .zero },
                              claimsPress: { [weak self] world in self?.claimsPress(at: world) ?? false },
                              pressed: { [weak self] world in self?.pressed(at: world) },
                              didClose: { [weak self, weak session] reason in
                                  guard let session else { return }
                                  self?.cardClosed(session, reason)
                              })
        guard editor.showCard(card) else {
            self.session = nil
            return false
        }
        resized()
        return true
    }

    // MARK: How it stands

    /// The look and the widths of a field for the zoom now.
    private func fit(_ session: WritingSession) {
        let view = session.view, size = session.wordsSize * editor.camera.zoom
        view.look = session.opening.rect != nil ? .typeName : size <= WritingStyle.smallest ? .small : .ordinary(size)
        view.widthRange = widthRange(for: session)
        view.nameColumn = session.role == .new ? nameColumn(for: session) : nil
        view.listIsAbove = listStandsAbove(session)
    }

    private func widthRange(for session: WritingSession) -> ClosedRange<CGFloat> {
        let look = session.view.look, scale = look.scale, zoom = editor.camera.zoom
        if look.isDark { return WritingStyle.typeNameWidth }
        if session.role == .new {
            let most = WritingStyle.newMost * scale, shape = editor.shapeContext.frame(of: session.shape)?.width ?? 0
            return max(WritingStyle.valueWidth, min(most, (shape - WritingStyle.newInset) * zoom))...most
        }
        // A type's row gives the field the room it has.
        if session.opening.cell.content == .formula {
            let room = max(WritingStyle.leastText, session.anchor.width * zoom)
            return room...room
        }
        let least = look == .small ? (session.isFormula ? WritingStyle.smallFormulaWidth : WritingStyle.smallValueWidth)
            : (session.isFormula ? WritingStyle.formulaWidth : WritingStyle.valueWidth)
        return least * scale...WritingStyle.most * scale
    }

    /// How wide the names of the shape's rows are, where the next value goes under others: its value stands under theirs.
    private func nameColumn(for session: WritingSession) -> CGFloat? {
        guard session.giver == nil, let record = editor.shape(inFile: session.shape), editor.registry.typeRows(of: record.kind) != nil,
              let value = editor.formulaPlaces(of: record).first(where: { $0.content == .value }), value.rect.minX > session.anchor.minX else { return nil }
        return (value.rect.minX - session.anchor.minX) * editor.camera.zoom - session.view.look.gap
    }

    /// The list goes over the field where the window has no room for it under it, and by a type's name always, whose shapes are under it.
    private func listStandsAbove(_ session: WritingSession) -> Bool {
        let view = session.view, room = editor.unobscuredViewport.insetBy(dx: WritingStyle.margin, dy: WritingStyle.margin)
        guard view.list != nil, !room.isNull else { return false }
        let mid = editor.camera.toView(session.anchor).midY, list = view.listHeight(in: room.size), top = mid - view.look.line / 2
        let fitsAbove = top - list >= room.minY, fitsBelow = top + (view.hasBox ? view.boxHeight(in: room.size) : view.look.line) + list <= room.maxY
        return fitsAbove && (view.look.isDark || !fitsBelow)
    }

    /// The text stands on the words it is over: the box as far before them as its padding, and its first line on theirs.
    private func placement(of session: WritingSession) -> CanvasCard.Placement {
        let view = session.view, look = view.look
        let leading = view.hasBox ? look.padding.width - session.wordsInset * editor.camera.zoom : WritingStyle.listOutset
        let list = view.listIsAbove ? view.listHeight(in: editor.unobscuredViewport.size) : 0
        return .over(leading: leading, line: look.line + 2 * list)
    }

    /// The field took another size: the board under it gives the room, and the host lays it out again.
    func resized() {
        guard let session, !session.isEnding else { return }
        editor.cardDidResize()
        if let light {
            let size = CGSize(width: editor.unobscuredViewport.width, height: .greatestFiniteMagnitude)
            let tall = session.view.boxHeight(in: size) / max(editor.camera.zoom, 0.01)
            light.writing = FormulaWriting(session.opening.cell, height: (tall * 8).rounded() / 8)
        }
        follow(session)
    }

    /// Where the words are now: the row moved, or its shape did.
    private func follow(_ session: WritingSession) {
        guard self.session === session, !session.isEnding else { return }
        if let offset = session.offset {
            guard let corner = editor.frame(inFile: session.shape)?.origin else { return }
            session.anchor.origin = CGPoint(x: corner.x + offset.x, y: corner.y + offset.y)
        } else if let place = editor.formulaPlace(for: session.opening.cell) {
            session.anchor = place.rect
            (session.wordsSize, session.wordsInset) = (place.wordsSize, place.wordsInset)
            // A formula's row is as tall as the whole field, whose first line is what stands at its top.
            session.anchor.size.height = min(place.rect.height, session.view.look.line / max(editor.camera.zoom, 0.01))
        }
        editor.moveCard(to: session.anchor)
    }

    // MARK: Closing

    /// Closes the field: what was typed is kept, the card comes down, and whoever had the keyboard takes it back.
    func finish(_ how: FormulaOpeningClose) {
        guard let session else { return }
        end(session, how)
        session.opening.closed(how)
    }

    /// The same, with whoever opened it told nothing yet: something follows in its place.
    func end(_ session: WritingSession, _ how: FormulaOpeningClose) {
        guard !session.isEnding else { return }
        settle(session)
        session.isEnding = true
        putBack(session)
        // Escape in a name leaves it as it was.
        if !(session.role == .name && how == .escaped) { takeIn(session) }
        takeDown(session)
        if editor.card?.id == AnyHashable(session.card) { editor.closeCard() }
    }

    /// Whatever else took the card down. A commit that took the shape is still being delivered, and there is nothing to write on it.
    private func cardClosed(_ session: WritingSession, _ reason: CanvasCardClosing) {
        guard self.session === session, !session.isEnding else { return }
        if reason != .shapeGone { settle(session) }
        session.isEnding = true
        putBack(session)
        if reason != .shapeGone { takeIn(session) }
        takeDown(session)
        session.opening.closed(.left)
    }

    /// What an input method has not finished is taken as it stands.
    private func settle(_ session: WritingSession) {
        session.view.name?.settle()
        session.view.entry.settle()
    }

    /// What was typed and is not in the file yet goes in as the field closes: the next value (kept as a draft where it has no name it can
    /// have), and a name. A value and a formula were written as they were typed.
    private func takeIn(_ session: WritingSession) {
        switch session.role {
        case .new: _ = addLine(session)
        case .name: _ = rename(session)
        case .cell, .list: break
        }
    }

    private func takeDown(_ session: WritingSession) {
        session.pause?.cancel()
        session.freshening?.cancel()
        session.asking?.cancel()
        session.factsTask?.cancel()
        session.titlesTask?.cancel()
        session.nearTask?.cancel()
        session.evaluating?.cancel()
        session.aiming?.cancel()
        session.words?.cancel()
        let wasPointing = session.pointed != nil
        session.pointed = nil
        if editor.heldSpot?.id.base is WritingSpot { editor.heldSpot = nil }
        editor.isHoverHeld = false
        if self.session === session { self.session = nil }
        light?.writing = nil
        editor.formulaFaces?.tryOut(nil)
        if wasPointing { editor.setNeedsDisplay() }
    }

    func putBack(_ session: WritingSession) {
        let putBack = session.putBack
        session.putBack = nil
        writing { putBack?() }
        takeBackName(session)
    }

    // MARK: Waiting

    /// The one way the field waits for anything (`EditorService`'s rule). A window can close during any wait, and the editor holds this
    /// service, which holds the editor `unowned`: so `wait` runs holding nothing of the field, which it must not name `self` in, and
    /// `land` is handed the field, looked up then, with what came of it, only where the session is still the open one and the task wasn't
    /// cancelled.
    func waiting<Value>(for session: WritingSession, on wait: @escaping @MainActor () async -> Value,
                        then land: @escaping @MainActor (InPlaceWriting, WritingSession, Value) -> Void) -> Task<Void, Never> {
        Task { @MainActor [weak self, weak session] in
            let value = await wait()
            guard !Task.isCancelled, let self, let session, self.session === session, !session.isEnding else { return }
            land(self, session, value)
        }
    }

    // MARK: The file

    /// Writes the file: the change that is heard of it is the field's own.
    func writing(_ body: () -> Void) {
        let was = isWritingFile
        isWritingFile = true
        defer { isWritingFile = was }
        body()
    }

    /// The step of what a session writes: the card's while it is up, else one of its own.
    func step(of session: WritingSession) -> FieldWriteStep {
        editor.card?.id == AnyHashable(session.card) ? .card(key: session.card) : .ownRun
    }

    private func answersDidLand(_ change: FormulaAnswersChange) {
        guard let session, !session.isEnding else { return }
        if change.slots[session.shape] != nil { refreshAnswer(of: session) }
        // What the field itself comes to is no news to the list.
        if change.slots.contains(where: { shape, slots in slots != [session.slot] || (session.giver == nil && shape != session.shape) }) { freshen(session) }
        follow(session)
    }
}

extension InPlaceWriting: EditorService {
    /// Another board is about to be shown: the field closes over the one it is on.
    public func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) { finish(.left) }

    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if session != nil, !isWritingFile { changed = true }
    }

    /// Somebody else changed the file with the field open: it goes by what is there now.
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard let session, !session.isEnding else { return changed = false }
        if changed {
            changed = false
            if !hearOthers(session) {
                // Nothing may be written before the commit is delivered.
                _ = editor.scheduler.schedule(after: .zero) { [weak self, weak session] in
                    guard let self, let session, self.session === session else { return }
                    finish(.left)
                }
                return
            }
            freshen(session)
        }
        follow(session)
    }
}
