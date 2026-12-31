import AppKit
import Canvas
import Geometry
import Mentions
import Titles

// A note dragged over a page's words: its words go on a line, in a blank, or in another note's place. What the pointer says is which, and the
// note goes back where it was.

/// What a drag over a page would do now, and the mark that shows where.
struct NoteAim {
    enum Kind {
        /// On a line, at an offset of the source; on a new line after it where `breaks`.
        case line(at: Int, breaks: Bool)
        /// Its blanks by this name, filled.
        case blank(String)
        /// Every use of this note, taken by the one dragged.
        case swap(ShapeID)
        /// Its own words: nothing to do.
        case its
    }

    let page: ShapeID
    let notes: [ShapeID]
    let kind: Kind
    /// Where the mark is, in world units: a caret, a line across the page's foot, or the blanks it fills. A note's words that are taken are lit where they're drawn.
    var mark: [CGRect] = []
    var said: String?
    /// The pointer, in world units.
    var at = CGPoint.zero
}

@MainActor
final class NoteDrag {
    private unowned let editor: CanvasEditor
    private let kit: KitID
    private var pages = KindOnBoard(SkillFile.kind)
    /// Nil over nothing that takes what's dragged.
    private(set) var aim: NoteAim?
    /// The notes being aimed, drawn small by the pointer.
    var carried: Carried? { aim.map { ($0.notes, $0.page, $0.at) } }

    /// The caret, or the blanks, and what letting go says it does.
    var shown: NoteAimMark? {
        aim.map { aim in
            let isBlank = if case .blank = aim.kind { true } else { false }
            return NoteAimMark(card: aim.page, mark: aim.mark, isBlank: isBlank, said: aim.said, at: aim.at)
        }
    }

    init(_ editor: CanvasEditor, kit: KitID) {
        self.editor = editor
        self.kit = kit
    }

    /// Whether letting go would take a note's words on a page for the one dragged, or finds them there already.
    func takes(_ note: ShapeID, on page: ShapeID) -> Bool {
        guard let aim, let entry = editor.service(PullEntry.self) else { return false }
        let taken: ShapeID? = switch aim.kind {
        case .swap(let old): old
        case .its: aim.notes.first
        case .line, .blank: nil
        }
        return taken == note && entry.skillPages(of: aim.page, on: editor.document).contains(page)
    }

    func target(_ ids: [ShapeID], _ pointer: Pointer) -> DropTarget? {
        aim = nil
        guard editor.isOn(kit) else { return nil }
        let held = pages.ids(in: editor).subtracting(ids)
        let under = held.filter { editor.shapeContext.frame(of: $0)?.contains(pointer.world) == true }
        guard !under.isEmpty, let entry = editor.service(PullEntry.self) else { return nil }
        let notes = ids.compactMap { editor.document[$0].flatMap(editor.noteShown) }
        guard !notes.isEmpty, notes.count == ids.count,
              let page = editor.paintOrder(in: CGRect(origin: pointer.world, size: .zero)).last(where: { under.contains($0.id) })?.typed(as: SkillFile.self),
              page.props.isPage, page.props.fold != .line, let frame = editor.shapeContext.frame(of: page.id) else { return nil }
        let sheet = sheet(of: page), local = CGPoint(x: pointer.world.x - frame.minX, y: pointer.world.y - frame.minY)
        guard var found = blank(at: local, on: sheet, of: page, notes) ?? use(at: local, on: sheet, of: page, notes, entry)
                ?? line(at: local, on: sheet, of: page, notes, under: frame.height)
        else { return nil }
        if case .blank(let name) = found.kind {
            found.mark = blanks(named: name, filledFrom: page.id, entry)
        } else {
            found.mark = found.mark.map { $0.offsetBy(dx: frame.minX, dy: frame.minY) }
        }
        found.at = pointer.world
        aim = found
        let step: String = switch found.kind {
        case .blank(let name): NoteAiming.fill(name)
        case .swap: NoteAiming.swapNote
        case .line, .its: NoteAiming.useNote
        }
        return DropTarget(page.id, step: step) { [weak entry] in entry?.drop(found, in: &$0) }
    }

    // MARK: What it's over

    private func sheet(of page: ShapeRecord<SkillFile>) -> PageSheet {
        PageSheet.of(page, reading: editor.shapeContext.layoutInput(PageReading.key, of: AnyShapeRecord(page)), looks: editor.service(PageLooks.self))
    }

    /// The box of each blank on a sheet.
    private func boxes(on sheet: PageSheet) -> [(name: String, boxes: [CGRect])] {
        sheet.lines.lazy.filter { $0.index != nil }.flatMap { line in
            line.line.blanks.map { blank in (blank.name, line.laid.boxes(of: blank, on: line.line).map { $0.offsetBy(dx: line.origin.x, dy: line.origin.y) }) }
        }
    }

    /// Every blank in view that a note let go on one of them fills: those by its name in the skill, in world units.
    private func blanks(named name: String, filledFrom page: ShapeID, _ entry: PullEntry) -> [CGRect] {
        let pages = Set(entry.skillPages(of: page, on: editor.document).filter { !editor.isReadOnly(inFile: $0) })
        let asked = NamedNote.key(name), camera = editor.camera
        let view = CGRect(origin: camera.origin, size: CGSize(width: editor.viewportSize.width / camera.zoom, height: editor.viewportSize.height / camera.zoom))
        return editor.paintOrder(in: view).filter { pages.contains($0.id) }.flatMap { record -> [CGRect] in
            guard let page = record.typed(as: SkillFile.self), page.props.isPage, page.props.fold != .line, let frame = editor.shapeContext.frame(of: page.id) else { return [] }
            return boxes(on: sheet(of: page)).filter { NamedNote.key($0.name) == asked }.flatMap(\.boxes)
                .map { $0.offsetBy(dx: frame.minX, dy: frame.minY) }
        }
    }

    /// A blank of this page, by the name it asks for.
    private func blank(at point: CGPoint, on sheet: PageSheet, of page: ShapeRecord<SkillFile>, _ notes: [AnyShapeRecord]) -> NoteAim? {
        boxes(on: sheet).first { $0.boxes.contains { $0.contains(point) } }.map { blank in
            NoteAim(page: page.id, notes: notes.map(\.id), kind: .blank(blank.name), said: NoteAiming.fill(blank.name))
        }
    }

    /// Words that are a note's: one note dragged takes its place.
    private func use(at point: CGPoint, on sheet: PageSheet, of page: ShapeRecord<SkillFile>, _ notes: [AnyShapeRecord], _ entry: PullEntry) -> NoteAim? {
        func face(_ found: (rect: CGRect, id: String, block: PageBlock)) -> CGRect { found.block.face?.offsetBy(dx: found.rect.minX, dy: found.rect.minY) ?? found.rect }
        guard notes.count == 1, let note = notes.first, let over = sheet.blocks.first(where: { face($0).contains(point) }),
              let old = entry.use(over.id, of: page.id) else { return nil }
        guard old.note != note.id else { return NoteAim(page: page.id, notes: [note.id], kind: .its) }
        guard let name = editor.saidName(note) else { return nil }
        let was = editor.file.record(old.note).flatMap(editor.saidName) ?? NamedNote.said(entry.noteName(of: old), isTitle: true)
        return NoteAim(page: page.id, notes: [note.id], kind: .swap(old.note),
                       said: NoteAiming.swap(was, for: name, in: entry.places(of: old.note, from: page.id)))
    }

    /// A line of the page's words: between two of them, on a line with none, or on one more under the last, in a card `height` tall.
    private func line(at point: CGPoint, on sheet: PageSheet, of page: ShapeRecord<SkillFile>, _ notes: [AnyShapeRecord], under height: CGFloat) -> NoteAim? {
        let names = notes.compactMap(editor.saidName)
        let body = sheet.lines.filter { $0.index != nil }
        guard names.count == notes.count, let first = body.first, let last = body.last else { return nil }
        var line = point.y < first.origin.y ? first : body.last { $0.origin.y <= point.y } ?? last
        let text = PageText(page.props.text), source = page.props.text as NSString
        var breaks = point.y >= line.origin.y + line.height && !line.line.text.isEmpty
        // Nothing goes into a block of code, where it would only be characters: after it.
        if var index = line.index, text.paragraphs.indices.contains(index), text.paragraphs[index].isCode {
            while text.paragraphs.indices.contains(index + 1), text.paragraphs[index + 1].isCode { index += 1 }
            line = body.first { $0.index == index } ?? line
            breaks = true
        }
        let start = line.index.flatMap { text.paragraphs.indices.contains($0) ? text.paragraphs[$0].range : nil }
        let said = NoteAiming.use(names)
        if breaks || start == nil {
            let y = line.origin.y + (breaks ? line.height : 0)
            var under = NoteAiming.caret(at: line.origin.x, on: CGRect(x: line.origin.x, y: y, width: 0, height: PageStyle.lineHeight), in: PageStyle.body)
            // Under the card's last line there's only its margin, too low for a caret: a line across it.
            if under.maxY > height - NoteAiming.caretMargin {
                under = CGRect(x: line.origin.x, y: (y + height - NoteAiming.caretWidth) / 2, width: line.width, height: NoteAiming.caretWidth)
            }
            let at = start?.upperBound ?? source.length
            return NoteAim(page: page.id, notes: notes.map(\.id), kind: .line(at: at, breaks: breaks || start == nil && source.length > 0 && !page.props.text.hasSuffix("\n")),
                           mark: [under], said: said)
        }
        let held = line.line.code + line.line.blanks.map(\.range) + line.line.hidden
        let caret = NoteAiming.nearest(point, of: NoteAiming.places(in: line.line.text, held: held).map { ($0, Self.caret(at: $0, of: line)) })
        guard let caret, let start else { return nil }
        return NoteAim(page: page.id, notes: notes.map(\.id), kind: .line(at: start.lowerBound + caret.at, breaks: false), mark: [caret.caret], said: said)
    }

    private static func caret(at place: Int, of line: PageSheet.Line) -> CGRect {
        let font = PageStyler.font(of: line.line), empty = CGRect(origin: line.origin, size: CGSize(width: 0, height: PageStyler.lineHeight(of: line.line.role)))
        guard let letter = NoteAiming.letter(by: place, of: line.line.text.utf16.count) else { return NoteAiming.caret(at: empty.minX, on: empty, in: font) }
        let rects = line.rects(of: letter.at..<letter.at + 1), row = (letter.isAfter ? rects.last : rects.first) ?? empty
        return NoteAiming.caret(at: letter.isAfter ? row.maxX : row.minX, on: row, in: font)
    }
}

extension NoteDrag: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { pages.follow(changes, in: editor) }
    func boardDidChange(_: BoardChange, in _: CanvasEditor) { pages.forget() }
}

extension PullEntry {
    /// How many of the uses in the page's skill are of a note.
    func places(of note: ShapeID, from page: ShapeID) -> Int {
        uses(of: note, among: skillPages(of: page, on: editor.document), in: editor.document).count
    }

    /// What a drag let go on a page does, in the drag's step.
    func drop(_ aim: NoteAim, in transaction: inout Transaction) {
        let page = aim.page
        guard let file = transaction.document[page]?.typed(as: SkillFile.self) else { return }
        let notes = aim.notes.compactMap { id in transaction.document[id].flatMap(editor.noteShown) }
        guard let note = notes.first else { return }
        switch aim.kind {
        case .its: break
        case .swap(let old):
            if let name = editor.noteName(note) { replace(old, with: note.id, named: name, from: page, in: &transaction) }
        case .blank(let name):
            guard let called = transaction.name(note, by: name, in: editor) else { return }
            for id in skillPages(of: page, on: transaction.document) where !editor.isReadOnly(inFile: id) { fill(name, with: note.id, named: called, on: id, in: &transaction) }
        case .line(let at, let breaks):
            var markers: [(id: String, note: NamedMarker)] = []
            var taken = file.props.text
            for note in notes {
                guard let name = editor.noteName(note) else { continue }
                var id = newID(on: page)
                while taken.contains(PullMarker.text(id)) || markers.contains(where: { $0.id == id }) { id = newID(on: page) }
                markers.append((id, NamedMarker(note: note.id, name: name)))
                taken += PullMarker.text(id)
            }
            let text = Self.putting(markers.map { PullMarker.text($0.id) }, at: at, breaks: breaks, in: file.props.text)
            transaction.update(page, as: SkillFile.self) { $0.props.text = text }
            for marker in markers { transaction.setPullFormula(kept(NoteUse.formula(marker.note.note, named: marker.note.name), on: page), marker.id, of: page) }
        }
    }

    struct NamedMarker {
        let note: ShapeID
        let name: String
    }

    /// Markers put into a page's words: alone on a line each is a line, several a list; in a sentence they're spaced as words, several with
    /// commas.
    static func putting(_ markers: [String], at: Int, breaks: Bool, in text: String) -> String {
        let source = text as NSString, at = min(max(0, at), source.length)
        func character(_ index: Int) -> Character? {
            index >= 0 && index < source.length ? UnicodeScalar(source.character(at: index)).map(Character.init) : nil
        }
        let before = breaks ? nil : character(at - 1), after = breaks ? nil : character(at)
        let round = NoteAiming.round(before: before, after: after, count: markers.count)
        var words = round.lead + markers.joined(separator: round.between) + round.tail
        if breaks { words = SourceLines.end(of: text) + words }
        return source.replacingCharacters(in: NSRange(location: at, length: 0), with: words)
    }
}

extension PluginRegistrar {
    /// A note, a frame of them, or a pill that names one, let go on a page's words. `kit` as `pulls(madeBy:)`'s.
    mutating func noteDropping(madeBy kit: KitID) {
        service { NoteDrag($0, kit: kit) }
        dropTarget { editor, ids, pointer in editor.service(NoteDrag.self)?.target(ids, pointer) }
        overlay(NoteAimOverlay { $0.service(NoteDrag.self)?.shown })
        raisesShapes(CarriedCards(carried: { $0.service(NoteDrag.self)?.carried }, drop: { _ in NoteAiming.captionRoom }))
    }
}

#if DEBUG
extension NoteAimInWords {
    /// Of a note carried over a page.
    @MainActor
    public init?(overPageIn editor: CanvasEditor) {
        guard let aim = editor.service(NoteDrag.self)?.shown else { return nil }
        self.init(aim)
    }
}
#endif
