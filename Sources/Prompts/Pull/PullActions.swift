import AppKit
import Canvas
import Formulas
import FullPage
import Geometry
import Mentions
import Selection

// What's done to a pull: its formula opened above its lines, or its note's name, the note a line came from gone to, the lines kept as typed
// text, or taken out.

extension CanvasEditor {
    /// A pull's words pressed: one note's words ask which note, and a second click goes to it; any other pull opens its formula.
    @discardableResult
    func pressPull(_ pull: String, of page: ShapeID, clicks: Int = 1) -> Bool {
        guard let use = service(PullEntry.self)?.use(pull, of: page) else { return openPullFormula(pull, of: page) }
        guard clicks > 1 else { return openNameField(pull, of: page) }
        goToNote(use.note)
        return true
    }

    /// Goes to a note, ready to type in it; to a frame, to see it.
    func goToNote(_ note: ShapeID) {
        guard file.record(note) != nil else { return }
        service(PageHooks.self)?.leave {
            closeCard()
            goTo([note])
        }
        _ = scheduler.schedule(after: .zero) { [weak self] in
            guard let self, let record = document[note], registry.isTextCard(record.kind), !isReadOnly(note) else { return }
            beginEditing(note)
        }
    }

    /// Opens a pull's formula in a row above its lines, which stay to be read; false where nothing can, or the page isn't on the board shown.
    @discardableResult
    func openPullFormula(_ pull: String, of page: ShapeID) -> Bool {
        endEditing()
        // A formula is written over the card: from a full page, the board first.
        if self.page != nil {
            closePage()
            goTo([page])
        }
        let slot = PullMarker.slot(pull)
        let row = pullRect(pull, of: page).map { rect in
            CGRect(x: rect.minX, y: rect.minY - PullStyle.formulaRise / camera.zoom - PageStyle.lineHeight / 2, width: rect.width, height: PageStyle.lineHeight)
        }
        return formulaLight?.open(FormulaOpening(FormulaCell(page, slot), part: .formula, over: row)) ?? false
    }

    /// Where a pull starts on its page's card, in world units: all of its lines, or the first line of words in a sentence.
    func pullRect(_ pull: String, of page: ShapeID) -> CGRect? {
        pullBlocks(of: page).first { $0.id == pull }.map { rect, _, block in block.face?.offsetBy(dx: rect.minX, dy: rect.minY) ?? rect }
    }

    /// Where a pull ends on its card, with what's said under it, in world units.
    func pullFoot(_ pull: String, of page: ShapeID) -> CGFloat? {
        // What's said of words in a sentence is under their line.
        pullBlocks(of: page).filter { $0.id == pull }.map { $0.rect.maxY + ($0.block.caption == nil ? 0 : PageStyle.captionHeight) }.max()
    }

    /// The same of each of a page's pulls: the purple, not the room round it.
    func pullRects(of page: ShapeID) -> [String: CGRect] {
        let faces = pullBlocks(of: page).map { rect, id, block in (id, block.face?.offsetBy(dx: rect.minX, dy: rect.minY) ?? rect) }
        return Dictionary(faces) { $0.union($1) }
    }

    /// The blocks a page's pulls stand in, in world units; what's pressed of each is from its corner.
    private func pullBlocks(of page: ShapeID) -> [(rect: CGRect, id: String, block: PageBlock)] {
        guard let record = document[page], let typed = record.typed(as: SkillFile.self), let frame = shapeContext.frame(of: record) else { return [] }
        let sheet = PageSheet.of(typed, reading: shapeContext.layoutInput(PageReading.key, of: record), looks: service(PageLooks.self))
        return sheet.blocks.map { ($0.rect.offsetBy(dx: frame.minX, dy: frame.minY), $0.id, $0.block) }
    }

    /// The pulled line a command is about: the one under the click, or else the one the keys are on.
    func pulledRow(for subject: CommandSubject) -> (page: ShapeID, row: PulledRow)? {
        guard subject.shapes.count == 1, let page = subject.shapes.first else { return nil }
        if let point = subject.point { return pulledRow(of: page, at: point).map { (page, $0) } }
        guard hasFocusedPart(for: subject), let row = focusedPart?.id.base as? PulledRow else { return nil }
        return (page, row)
    }

    func pulledRow(of page: ShapeID, at point: CGPoint) -> PulledRow? { Self.pulledRow(in: pullBlocks(of: page), at: point) }

    /// Where one line of a pull is on its card, in world units.
    func pulledRowRect(_ row: PulledRow, of page: ShapeID) -> CGRect? {
        for (rect, _, block) in pullBlocks(of: page) {
            if let press = block.presses.first(where: { $0.id as? PulledRow == row }) { return press.rect.offsetBy(dx: rect.minX, dy: rect.minY) }
        }
        return nil
    }

    private static func pulledRow(in blocks: [(rect: CGRect, id: String, block: PageBlock)], at point: CGPoint) -> PulledRow? {
        for (rect, _, block) in blocks where rect.contains(point) {
            let within = CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)
            return block.presses.first { $0.rect.contains(within) }?.id as? PulledRow
        }
        return nil
    }

    /// The note a line came from; for one note's words, that note where no line says.
    func pulledNote(_ row: PulledRow, of page: ShapeID) -> ShapeID? {
        let lines = promptBoard?.answer(to: row.pull, on: page)?.lines ?? []
        let line = lines.indices.contains(row.index) ? lines[row.index].source.flatMap { file.record($0) == nil ? nil : $0 } : nil
        return line ?? service(PullEntry.self)?.use(row.pull, of: page).flatMap { file.record($0.note) == nil ? nil : $0.note }
    }

    /// Goes to the note a line came from: one that's named ready to type in, any other to see.
    func goToPulledNote(_ row: PulledRow, of page: ShapeID) {
        guard let note = pulledNote(row, of: page) else { return }
        if service(PullEntry.self)?.use(row.pull, of: page) != nil { goToNote(note) } else { goTo([note]) }
    }

    /// A pull's items while its page is typed in, where its lines were clicked: what they are on the card.
    func pullItems(in text: PageTextView) -> [NSMenuItem] {
        let page = text.page
        // Found in the sheet typed on, which on a full page isn't the card's.
        guard let point = text.menuPoint, let blocks = service(PageHooks.self)?.typedBlocks(of: page),
              let row = Self.pulledRow(in: blocks, at: point) else { return [] }
        let isUse = service(PullEntry.self)?.use(row.pull, of: page) != nil
        let note = pulledNote(row, of: page).map { note in
            NSMenuItem(title: PullStyle.goToNote) { [weak self] in if isUse { self?.goToNote(note) } else { self?.goFromPage(to: note) } }
        }
        guard !isReadOnly(inFile: page) else { return note.map { [$0] } ?? [] }
        let asks = NSMenuItem(title: isUse ? PullStyle.useAnother : PullStyle.editFormula) { [weak self] in self?.pressPull(row.pull, of: page) }
        return [asks] + (note.map { [$0] } ?? [])
            + [NSMenuItem(title: PullStyle.keepAsText) { [weak self] in self?.keepPullAsText(row.pull, of: page) },
               NSMenuItem(title: PullStyle.remove) { [weak self] in self?.removePull(row.pull, of: page) }]
    }

    /// The lines as typed text, the formula gone: one step. A line that would run a command stays out, as it does of the folder.
    func keepPullAsText(_ pull: String, of page: ShapeID) {
        guard let board = file.board(containing: page), let text = shape(inFile: page)?.typed(as: SkillFile.self)?.props.text,
              promptBoard?.answer(to: pull, on: page)?.lines != nil else { return }
        // As the folder has them.
        let written = CommandGuard.write(text) { [promptBoard] in promptBoard?.answer(to: $0.id, on: page)?.lines.map(\.text) ?? [] }
        guard let span = written.pulled.first(where: { $0.pull == pull }) else { return }
        let said = (written.text as NSString).substring(with: NSRange(span.range))
        let words = said.isEmpty ? [] : said.components(separatedBy: SourceLines.end(of: text))
        endEditing()
        transact(on: board, PullStyle.keepAsText) { _ = $0.keepAsText(pull, of: page, saying: words) }
    }

    /// Takes a pull's lines and formula out of its page: one step.
    func removePull(_ pull: String, of page: ShapeID) {
        guard let board = file.board(containing: page) else { return }
        endEditing()
        transact(on: board, PullStyle.removeStep) { transaction in
            guard let text = transaction.document[page]?.typed(as: SkillFile.self)?.props.text else { return }
            transaction.update(page, as: SkillFile.self) { $0.props.text = PullMarker.replacing(pull, in: text, by: []) }
            transaction.setPullFormula(nil, pull, of: page)
        }
    }
}

extension CanvasCommand {
    static let editPullFormula: CanvasCommand = "editPullFormula"
    static let useAnotherNote: CanvasCommand = "useAnotherNote"
    static let goToPulledNote: CanvasCommand = "goToPulledNote"
    static let keepPullAsText: CanvasCommand = "keepPullAsText"
    static let removePull: CanvasCommand = "removePull"
}
