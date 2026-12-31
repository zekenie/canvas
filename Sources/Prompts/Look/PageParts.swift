import AppKit
import Canvas

/// What another part puts into a page's drawing: how a link's pill reads, and what a pull's marker shows. Each sets its own on the editor's
/// `PageLooks`, and says `changed` when what it answers changes with no change to the page.
///
/// What's answered follows from the page's record and its `PageReading`: the card's height does.
@MainActor
public final class PageLooks {
    private unowned let editor: CanvasEditor
    /// Nil, or an answer of nil: as the page's own `links` say.
    public var pill: (@MainActor (_ link: PageText.Link, _ page: ShapeRecord<SkillFile>) -> PagePill?)?
    /// What stands where a pull's marker is, `width` wide at most. Nil, or an answer of nil: the marker, as it's written.
    public var block: (@MainActor (_ marker: PullMarker, _ page: ShapeRecord<SkillFile>, _ reading: PageReading, _ width: CGFloat) -> PageBlock?)?
    let sheets = PageSheetMemo()

    public init(editor: CanvasEditor) { self.editor = editor }

    public func changed(_ pages: Set<ShapeID>) {
        sheets.clear()
        editor.shapesDidChangeLayout(pages)
    }
}

extension PageLooks: EditorService {}

/// A link as its pill says it.
public struct PagePill: Hashable, Sendable {
    public var label: String
    /// No file is there: dashed, and said.
    public var isMissing: Bool
    /// The file it goes to, and the heading in it.
    public var target: ShapeID?
    public var anchor: String?
    /// The path as the page's words say it, for what a missing one offers.
    public var path: String?

    /// What it reads.
    var said: String { isMissing ? "\(label) · missing" : label }

    public init(label: String, isMissing: Bool = false, target: ShapeID? = nil, anchor: String? = nil, path: String? = nil) {
        self.path = path
        self.label = label
        self.isMissing = isMissing
        self.target = target
        self.anchor = anchor
    }
}

/// What stands in a marker's place: one unbreakable run of the text, `size` big, drawn by `draw`; or words that flow with their sentence.
public struct PageBlock {
    /// Two with one key and size draw the same.
    public var key: AnyHashable
    public var size: CGSize
    /// What of it looks like the block, from its corner, where that isn't all of it: what's opened over it goes by this.
    public var face: CGRect?
    /// What's wrong with it, said under its line: for one in a sentence, which has no room of its own for it.
    public var caption: String?
    /// What of it is pressed, from its corner, each by an id no other of the page has: a line, that lights the card it's of. None, and the
    /// block is pressed as one (`PageHooks.pressBlock`).
    public var presses: [CardPress]
    public var draw: @MainActor (CGRect) -> Void
    /// Words in a sentence, which flow with it in place of standing as one: it's they that are drawn, a line's part at a time.
    var flow: PageFlow?

    /// What one line of words that flow stands in, at `rect`.
    @MainActor
    func part(at rect: CGRect) -> PageBlock {
        var part = self
        part.size = rect.size
        let face = CGRect(x: 0, y: PageStyle.inlineGap, width: rect.width, height: rect.height - PageStyle.inlineGap)
        part.face = face
        part.presses = presses.map {
            var press = $0
            press.rect = face
            return press
        }
        return part
    }

    public init(key: AnyHashable, size: CGSize, face: CGRect? = nil, caption: String? = nil, presses: [CardPress] = [], draw: @escaping @MainActor (CGRect) -> Void) {
        self.key = key
        self.size = size
        self.face = face
        self.caption = caption
        self.presses = presses
        self.draw = draw
    }
}
