import AppKit
import Canvas
import FullPage

/// A page of a skill's text, typed in as its card is, or a script or a picture, to be read.
final class FileBody: ScrolledBody, PageBody {
    private let file: ShapeID
    private unowned let editor: CanvasEditor
    let surface: FileSurface
    private(set) var words: PageEditorView?
    private var asset: AssetPane?
    private var query = ""

    init(_ file: ShapeID, editor: CanvasEditor) {
        self.file = file
        self.editor = editor
        surface = FileSurface(file, editor: editor)
        super.init()
        surface.left = { [weak editor] in editor?.pages?.leaveContents() }
        surface.popUp = { [weak self] menu in self?.popUp(menu) }
        surface.width = sheetWidth
        // What's typed next is a step of its own.
        keyboardLeft = { [weak editor] in editor?.undoHistory.seal() }
        document.draws = { [weak self] rect in self?.drawSheet(in: rect) }
        guard let record = surface.shape else { return }
        guard record.props.isPage else {
            let pane = AssetPane(file, editor: editor)
            pane.leave = surface.left
            document.addSubview(pane)
            asset = pane
            return
        }
        let words = PageEditorView(surface: surface)
        words.didLayOut = { [weak self] in self?.place($0) }
        document.addSubview(words)
        self.words = words
        editor.promptBoard?.typedInFull = { [weak words, file] in words?.hasKeyboard == true ? file : nil }
        if let sheet = words.sheet { place(sheet) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var column: CGRect { FullStyle.column(in: bounds.width) }
    /// A card's sheet has its margins inside its width: the words are in the column.
    private var sheetWidth: CGFloat { column.width + PageStyle.side * 2 }
    private var origin: CGPoint { CGPoint(x: max(0, column.minX - PageStyle.side), y: column.minY) }

    override func arrange() {
        surface.width = sheetWidth
        if let asset {
            asset.frame = CGRect(origin: column.origin, size: CGSize(width: column.width, height: asset.height(for: column.width)))
            size(height: asset.frame.maxY + FullStyle.foot)
        }
        words?.recompose()
    }

    private func place(_ sheet: PageSheet) {
        guard let words else { return }
        let frame = CGRect(origin: origin, size: CGSize(width: sheet.width, height: sheet.height))
        if words.frame != frame {
            words.frame = frame
            words.bounds = CGRect(origin: .zero, size: frame.size)
        }
        size(height: frame.maxY + FullStyle.foot)
        anchors = headingAnchors(sheet)
        mark(query)
    }

    private func drawSheet(in rect: CGRect) {
        guard let words, let sheet = words.sheet, let cg = NSGraphicsContext.current?.cgContext else { return }
        sheet.draw(at: words.frame.origin, in: cg, clip: rect, leaving: { words.texts[$0] != nil })
    }

    private func headingAnchors(_ sheet: PageSheet) -> [(part: AnyHashable, y: CGFloat)] {
        let page = PageSheet.read(surface.shape?.props.text ?? "")
        return page.headings.compactMap { heading in
            y(atSource: heading.line.lowerBound, of: page, on: sheet).map { (AnyHashable(PartID.heading(heading.anchor)), $0 + origin.y) }
        }
    }

    private func y(atSource offset: Int, of page: PageText, on sheet: PageSheet) -> CGFloat? {
        guard let index = page.paragraphs.lastIndex(where: { $0.range.lowerBound <= offset }) else { return nil }
        return sheet.lines.first { $0.index == index }?.origin.y
    }

    private func y(ofPlace part: AnyHashable) -> CGFloat? {
        if let y = y(of: part) { return y }
        guard let sheet = words?.sheet else { return nil }
        if let place = part.base as? PullPlace { return sheet.blocks.first { $0.id == place.pull }.map { $0.rect.minY + origin.y } }
        return nil
    }

    // MARK: PageBody

    func reveal(_ part: AnyHashable) {
        layoutSubtreeIfNeeded()
        if let y = y(ofPlace: part) { scroll(to: y - FullPage.PageStyle.contentsTop) }
    }

    override var spot: PageSpot {
        var spot = super.spot
        spot.typing = words?.caret.map { AnyHashable(PagePlace.caret($0)) }
        return spot
    }

    func focus(_ part: AnyHashable?) {
        if case .caret(let caret)? = part?.base as? PagePlace, let words { return words.caret(atSource: caret) }
        if let part { reveal(part) }
        guard let words else {
            _ = window?.makeFirstResponder(asset?.entry ?? self)
            return
        }
        let heading = part.flatMap { part in
            PageSheet.read(surface.shape?.props.text ?? "").headings.first { AnyHashable(PartID.heading($0.anchor)) == part }
        }
        if let heading {
            words.caret(atSource: heading.line.upperBound)
        } else if let entry = words.entry {
            window?.makeFirstResponder(entry)
        }
    }

    func mark(_ query: String) {
        self.query = query
        words?.mark(query)
        asset?.mark(query)
    }

    func refresh(_ changes: ChangeSet) {
        guard surface.shape != nil else { return }
        surface.forget()
        words?.recompose()
        asset?.read()
        if asset != nil { arrange() }
        document.needsDisplay = true
    }

    var keyboardEntry: NSView? { words?.entry ?? asset?.entry }

    private func popUp(_ menu: NSMenu) {
        guard let window else { return }
        let caret = (window.firstResponder as? NSTextView).map { window.convertFromScreen($0.firstRect(forCharacterRange: $0.selectedRange(), actualRange: nil)).origin }
        menu.popUp(positioning: nil, at: convert(caret ?? window.mouseLocationOutsideOfEventStream, from: nil), in: self)
    }
}
