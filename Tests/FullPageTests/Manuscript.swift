import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import FullPage

// A kind nothing like rows of forms, for the tests alone: one long text, whose lines that start with "#" are its headings, a part each.
// What it takes to have a page is all here, so what the page asks of a kind is seen by reading it.

struct Manuscript: BoxShapeProps {
    static let kind: ShapeKind = "manuscript"
    static let properties = Properties<Manuscript> {
        Property("frame", \.frame).required()
        Property("text", \.text)
        Property("name", \.name)
    }
    var frame: CGRect
    var text: String
    var name: String

    init(_ text: String, name: String = "Handbook", frame: CGRect = CGRect(x: 100, y: 100, width: 200, height: 160)) {
        self.frame = frame
        self.text = text
        self.name = name
    }

    init() { self.init("") }

    struct Heading: Equatable {
        var index: Int
        var depth: Int
        var words: String
        var range: NSRange
        /// The text down to the next heading.
        var body: String
    }

    static func headings(of text: String) -> [Heading] {
        var found: [Heading] = [], at = 0
        for line in text.components(separatedBy: "\n") {
            let length = (line as NSString).length, marks = line.prefix { $0 == "#" }.count
            if marks > 0 {
                found.append(Heading(index: found.count, depth: marks - 1, words: line.dropFirst(marks).trimmingCharacters(in: .whitespaces),
                                     range: NSRange(location: at, length: length), body: ""))
            } else if !found.isEmpty {
                found[found.count - 1].body += line + "\n"
            }
            at += length + 1
        }
        return found
    }
}

struct ManuscriptDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Manuscript>, in context: RenderContext) {
        context.fillWithShadow(CGPath(rect: shape.frame, transform: nil), .white)
    }
}

/// Parts a page has that its shape's text doesn't: what a kind hears from outside the file.
final class Arrivals {
    var titles: [String] = []
}

extension Arrivals: EditorService {}

/// A heading is known by where it is among them: what a page is given for an id is the kind's to say.
struct ManuscriptPage: DetailPage {
    func parts(of shape: ShapeRecord<Manuscript>, in editor: CanvasEditor) -> [PagePart] {
        let headings = Manuscript.headings(of: shape.props.text)
        return headings.map { heading in
            PagePart(id: heading.index, label: PageLabel(heading.words), depth: heading.depth,
                     searchText: heading.body.components(separatedBy: "\n").filter { !$0.isEmpty })
        } + (editor.service(Arrivals.self)?.titles ?? []).enumerated().map { PagePart(id: headings.count + $0.offset, label: PageLabel($0.element)) }
    }

    func makeBody(of shape: ShapeRecord<Manuscript>, in editor: CanvasEditor) -> any PageBody { ManuscriptBody(shape: shape.id, editor: editor) }

    func summary(of shape: ShapeRecord<Manuscript>, in editor: CanvasEditor) -> String? {
        "\(parts(of: shape, in: editor).count) headings"
    }
}

/// The whole text in one text view.
final class ManuscriptBody: NSView, PageBody, NSTextViewDelegate {
    let shape: ShapeID
    unowned let editor: CanvasEditor
    let scroll = NSScrollView()
    let text = NSTextView()
    var onPartAtTop: (@MainActor (AnyHashable) -> Void)?
    private(set) var marked: [String] = []

    init(shape: ShapeID, editor: CanvasEditor) {
        self.shape = shape
        self.editor = editor
        super.init(frame: CGRect(x: 0, y: 0, width: 700, height: 500))
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.allowsUndo = false
        text.delegate = self
        text.font = .systemFont(ofSize: 15)
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        addSubview(scroll)
        read()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var stored: String { editor.document[shape]?.typed(as: Manuscript.self)?.props.text ?? "" }
    private var headings: [Manuscript.Heading] { Manuscript.headings(of: text.string) }

    override func layout() {
        super.layout()
        scroll.frame = bounds
    }

    private func read() {
        text.isEditable = !editor.isReadOnly(shape)
        guard text.string != stored else { return }
        let caret = text.selectedRange()
        text.string = stored
        text.setSelectedRange(NSRange(location: min(caret.location, (stored as NSString).length), length: 0))
    }

    func textDidChange(_ notification: Notification) {
        let words = text.string
        editor.transact("Edit Text") { $0.update(shape, as: Manuscript.self) { $0.props.text = words } }
    }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(cancelOperation(_:)) else { return false }
        editor.pages?.leaveContents()
        return true
    }

    // MARK: PageBody

    private func top(of heading: Manuscript.Heading) -> CGFloat {
        guard let layout = text.layoutManager, let container = text.textContainer else { return 0 }
        layout.ensureLayout(for: container)
        return layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: heading.range, actualCharacterRange: nil), in: container).minY
    }

    private func scroll(to y: CGFloat) {
        layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: CGPoint(x: 0, y: min(max(0, y), max(0, text.frame.height - scroll.contentSize.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func heading(_ part: AnyHashable?) -> Manuscript.Heading? { headings.first { AnyHashable($0.index) == part } }

    func reveal(_ part: AnyHashable) { if let heading = heading(part) { scroll(to: top(of: heading)) } }

    func focus(_ part: AnyHashable?) {
        if case .caret(let at)? = part?.base as? Place { text.setSelectedRange(NSRange(location: at, length: 0)) }
        if let heading = heading(part) {
            reveal(heading.index)
            text.setSelectedRange(NSRange(location: heading.range.location, length: 0))
        }
        window?.makeFirstResponder(text)
    }

    func mark(_ query: String) { marked.append(query) }
    func refresh(_ changes: ChangeSet) { read() }

    /// Where its words are typed.
    private enum Place: Hashable { case caret(Int) }

    var spot: PageSpot {
        let y = scroll.contentView.bounds.minY, typing = window?.firstResponder === text ? AnyHashable(Place.caret(text.selectedRange().location)) : nil
        guard let heading = headings.last(where: { top(of: $0) <= y + 1 }) ?? headings.first else { return PageSpot(part: nil, offset: y, typing: typing) }
        return PageSpot(part: heading.index, offset: y - top(of: heading), typing: typing)
    }

    func go(to spot: PageSpot) {
        guard let heading = heading(spot.part) else { return scroll(to: spot.offset) }
        scroll(to: top(of: heading) + spot.offset)
    }

    var keyboardEntry: NSView? { text }
}

extension Manuscript {
    /// Twelve headings, one under another, each with a screen of words.
    static let handbook = (1...12).map { number in
        "\(number % 3 == 1 ? "#" : "##") Chapter \(number)\n" + (1...30).map { "Line \($0) of chapter \(number)." }.joined(separator: "\n")
            + (number == 7 ? "\nThe lighthouse keeper has the key." : "")
    }.joined(separator: "\n")
}

struct ManuscriptPlugin: CanvasPlugin {
    var id: PluginID { "manuscripts" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.service { _ in Arrivals() }
        registrar.shape(ManuscriptDefinition()) { manuscript in
            manuscript.fullPage(ManuscriptPage())
            manuscript.accessibility { shape, _ in AccessibleTraits(name: shape.props.name) }
        }
    }
}
