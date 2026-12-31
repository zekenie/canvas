import AppKit
import Chrome

/// One row of a caret list: a section's header, an item that can be picked, or the one row an
/// empty list shows instead (quiet: "No matches"). Only an item's row can be highlighted and
/// picked.
public enum CaretListRow: Equatable {
    case header(String)
    case item(CaretListItem)
    case empty(String)

    /// The item a row picks; nil for a header or an empty state.
    public var item: CaretListItem? {
        if case .item(let item) = self { item } else { nil }
    }
}

/// An address a row's detail says: a lead ("Note · ", for a shape called like another), then the steps, outermost
/// first, and the characters of each step's name the query matched (ranges of `Character` offsets in the name; none,
/// or one list a step, for steps nothing matched). A row too narrow for all of it folds the steps (`PlaceFold`),
/// keeping those the query matched when it can.
public struct CaretPlace: Equatable {
    public var lead: String
    public var steps: [PlaceStep]
    public var matched: [[Range<Int>]]

    public init(lead: String = "", steps: [PlaceStep], matched: [[Range<Int>]] = []) {
        self.lead = lead
        self.steps = steps
        self.matched = matched
    }

    func matched(at index: Int) -> [Range<Int>] { matched.indices.contains(index) ? matched[index] : [] }

    /// What a row with `room` points for its detail says, as text: the lead and the steps folded in the list's detail
    /// fonts, "Note · Shop › … › Disputes".
    @MainActor public func text(in room: CGFloat) -> String {
        let (regular, bold) = CaretListRowsView.detailFonts()
        let width = CaretListRowsView.placeWidth(self, regular: regular, bold: bold)
        let lead = ceil(NSAttributedString(string: self.lead, attributes: [.font: regular]).size().width)
        return self.lead + CaretListRowsView.placeLine(self, room: room - lead, width: width).line.text
    }
}

/// What an item's row shows, one line: a symbol in its tint, the title with its matched characters
/// in semibold, a symbol after the title (a read-only shape's lock), and a detail at the trailing
/// end, in the secondary color, its matched characters in semibold too. A title cut short ends in "…". What the item is to its list's
/// owner (a shape, a keyword) is the owner's: it knows its items by their rows' indexes.
public struct CaretListItem: Equatable {
    public var title: String
    /// The title's characters the query matched, as ranges of `Character` offsets
    /// (`FuzzyMatch.matched`).
    public var matched: [Range<Int>]
    /// The title's font (a code editor's, say), its matched characters in its bold; nil for the
    /// list's, the system's at `TextEditingStyle.caretListLabelSize`, matched in its semibold.
    public var font: NSFont?
    /// An SF Symbol before the title; nil for none, and no room kept for one.
    public var symbol: String?
    /// The symbol's color; nil for the secondary label's.
    public var tint: NSColor?
    public var detail: String?
    /// The detail's characters the query matched, as ranges of `Character` offsets in `detail`, set
    /// in semibold as the title's are (a path's names, in Jump To). They aren't said: `spoken` is.
    public var detailMatched: [Range<Int>]
    /// The detail's characters set fainter, as ranges of `Character` offsets in `detail`: a path's
    /// untitled container, shown by its kind's name, never matched.
    public var detailDimmed: [Range<Int>]
    /// Whether a detail too long for its room is cut at its start, with "…" there, not at its end: a path
    /// ("Alpha › Beta") is told by the container its shape is in, which is last.
    public var detailTruncatesHead: Bool
    /// How many of the detail's first characters keep their room beside a title too long for the row, which has the rest: a board's name, before
    /// words that are only a taste. nil: the detail keeps its share of the row, whatever it says.
    public var detailKeeps: Int?
    /// Where the shape is, as steps, when the detail is an address: the row folds it in the room it has
    /// (`PlaceFold`, as the pill's line and the table of contents' rows do) and draws it after `detail`'s lead,
    /// in place of `detail`, which stays what the row says and is searched by.
    public var place: CaretPlace?
    /// An SF Symbol right after the title, in the detail's color.
    public var trailingSymbol: String?
    /// Whether a line one point thick sets the row off from the one above it (a row of another kind,
    /// last in its list).
    public var separated: Bool
    /// The color of a capsule the symbol and title are drawn in (a type's, in `/is-a`'s list); its
    /// highlight is then a pale fill, since the row's text is drawn for its own color and would not
    /// read on the accent. nil: a row drawn as every other is.
    public var chip: NSColor?
    /// What a chip's symbol and title are drawn in: white, unless the chip's color is one white
    /// doesn't read on (a yellow).
    public var chipInk: NSColor?
    /// What VoiceOver says for the row.
    public var spoken: String
    /// An action rather than words to put in ("New type Problem"): what Return picks in a list that picks only actions
    /// on Return (`CaretList.returnPicks`, `.actionsOnly`).
    public var isAction: Bool
    /// A row that is a setting, on or off, drawn with a switch at its trailing end, in place of a detail; nil for a row that is none.
    /// Picking it is the owner's to turn it over.
    public var isSwitchOn: Bool?
    /// A row that is one of several to choose, ticked or not: the tick stands where a symbol would, in its place, and its room is kept where it's
    /// off, so the titles line up. Off, nothing is drawn, highlighted or not. nil for a row that is none.
    public var isTicked: Bool?

    /// `spoken` nil: the title, then the detail ("type, keyword").
    public init(_ title: String, matched: [Range<Int>] = [], font: NSFont? = nil, symbol: String? = nil, tint: NSColor? = nil,
                detail: String? = nil, detailMatched: [Range<Int>] = [], detailDimmed: [Range<Int>] = [], detailTruncatesHead: Bool = false, detailKeeps: Int? = nil,
                place: CaretPlace? = nil,
                trailingSymbol: String? = nil, separated: Bool = false,
                chip: NSColor? = nil, chipInk: NSColor? = nil, spoken: String? = nil, isAction: Bool = false, isSwitchOn: Bool? = nil, isTicked: Bool? = nil) {
        self.isSwitchOn = isSwitchOn
        self.isTicked = isTicked
        self.title = title
        self.matched = matched
        self.font = font
        self.symbol = symbol
        self.tint = tint
        self.detail = detail
        self.detailMatched = detailMatched
        self.detailDimmed = detailDimmed
        self.detailTruncatesHead = detailTruncatesHead
        self.detailKeeps = detailKeeps
        self.place = place
        self.trailingSymbol = trailingSymbol
        self.separated = separated
        self.chip = chip
        self.chipInk = chipInk
        self.spoken = spoken ?? detail.map { "\(title), \($0)" } ?? title
        self.isAction = isAction
    }

    /// Whether room is kept before the title, for a symbol or a tick.
    var hasLead: Bool { symbol != nil || isTicked != nil }
}

/// How big a caret list is: its owner's, since each list has its own (the `@` picker's rows are
/// its shapes, taller than a completion's). Its look (insets, fonts, corners) is every list's,
/// `TextEditingStyle`'s. Points, the same at any zoom.
public struct CaretListMetrics: Equatable, Sendable {
    public var width: CGFloat
    /// How wide it may grow for a row that `width` would cut, which it then stays while it's open; nil: it's `width` whatever its rows say.
    public var widest: CGFloat?
    public var rowHeight: CGFloat
    /// How many rows show at once: the list scrolls past them, and a page moves this many.
    public var rowsShown: Int
    /// Between the anchor's line and the list.
    public var offset: CGFloat

    public init(width: CGFloat, widest: CGFloat? = nil, rowHeight: CGFloat, rowsShown: Int, offset: CGFloat) {
        self.width = width
        self.widest = widest
        self.rowHeight = rowHeight
        self.rowsShown = rowsShown
        self.offset = offset
    }
}

/// A list shown at a text view's caret, while it's open: its rows, and which row is highlighted.
/// It's the model, headless, of every such list in the app (Mentions' `@` picker, a code editor's
/// completions), shown in a `CaretListWindow`. Its owner says what it lists (`setRows`), when it
/// opens and closes, what the query is and what a pick does; the list keeps the highlight, moves
/// it, and says what each command the keys send does to it (`perform`).
@MainActor
public final class CaretList {
    /// What a command the keys send does while the list is open.
    public enum Action: Hashable, Sendable {
        case moveUp, moveDown, pageUp, pageDown, pick, close
        /// Close the list and let the key go on as it would with no list (Tab with nothing to pick, ⇧Tab).
        case closeAndPass
    }

    /// What Return does with the highlighted row: picks it, whatever it is (every list's, `.always`), or only an action
    /// (`.actionsOnly`: a row written as a line, where Return after a word commits the line, so it never picks words, and
    /// does "New type Problem"); Tab picks either way.
    public enum ReturnPicks: Hashable, Sendable { case always, actionsOnly }

    public let metrics: CaretListMetrics
    /// What Return picks: every row unless set.
    public var returnPicks: ReturnPicks = .always
    /// What it lists.
    public private(set) var rows: [CaretListRow] = []
    /// The index in `rows` of the highlighted row, always an item's; nil when none can be picked.
    public private(set) var highlighted: Int?
    /// Called after the rows or the highlight change.
    public var onChange: (@MainActor () -> Void)?

    public init(metrics: CaretListMetrics, rows: [CaretListRow] = []) {
        self.metrics = metrics
        self.rows = rows
        highlighted = firstByItself
    }

    /// Lists `rows`, the first item highlighted, or the item at `highlighting` (a row the owner says is the default: an action
    /// nothing else listed is called so). Where Return does only actions (`.actionsOnly`), one nobody said is the default is
    /// never highlighted by itself, so Return is the text's until the person goes to it (↓, the pointer): a list of nothing
    /// else opens with none highlighted. Nor is a switch in any list: it's set beside what's listed, and matches nothing typed.
    public func setRows(_ rows: [CaretListRow], highlighting: Int? = nil) {
        self.rows = rows
        highlighted = highlighting.flatMap { rows.indices.contains($0) && rows[$0].item != nil ? $0 : nil }
            ?? firstByItself
        onChange?()
    }

    /// The row highlighted with nobody going to it.
    private var firstByItself: Int? {
        rows.firstIndex { row in row.item.map { $0.isSwitchOn == nil && (returnPicks == .always || !$0.isAction) } ?? false }
    }

    /// How tall its rows are, as many as show at once.
    var shownHeight: CGFloat { CGFloat(min(max(rows.count, 1), metrics.rowsShown)) * metrics.rowHeight }

    /// The highlighted row's item.
    public var highlightedItem: CaretListItem? { highlighted.flatMap { rows[$0].item } }

    /// The indexes of the rows that can be highlighted, in order.
    private var selectable: [Int] { rows.indices.filter { rows[$0].item != nil } }

    /// Highlights a row (the pointer's over it); a header or an empty state highlights nothing new.
    public func highlight(row index: Int) {
        guard rows.indices.contains(index), rows[index].item != nil, highlighted != index else { return }
        highlighted = index
        onChange?()
    }

    /// Moves the highlight `steps` items down (up, if negative): by one it wraps around the ends,
    /// by more (a page) it stops at them. With none highlighted, to the first (the last, going up).
    public func moveHighlight(by steps: Int) {
        let selectable = selectable
        guard !selectable.isEmpty else { return }
        let next = highlighted.flatMap { selectable.firstIndex(of: $0) }.map { current in
            abs(steps) == 1 ? (current + steps + selectable.count) % selectable.count : min(max(current + steps, 0), selectable.count - 1)
        } ?? (steps < 0 ? selectable.count - 1 : 0)
        guard selectable[next] != highlighted else { return }
        highlighted = selectable[next]
        onChange?()
    }

    // MARK: Keys

    /// What a text view command does while the list is open, if it takes it: ↑/↓ (and ⌃P/⌃N)
    /// move the highlight, Page Up/Down (and ⌥) by a page, Return and Tab pick (Return only an action in a list that picks
    /// only actions on Return, `returnPicks`; ⇧Tab closes and passes), Escape, ⌥⎋ and F5
    /// (`complete:`) close. Every other command (←/→ among them) is the text view's.
    public static func action(for command: Selector) -> Action? {
        switch command {
        case #selector(NSResponder.moveUp(_:)): .moveUp
        case #selector(NSResponder.moveDown(_:)): .moveDown
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): .pageUp
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): .pageDown
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): .pick
        case #selector(NSResponder.insertBacktab(_:)): .closeAndPass
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.complete(_:)): .close
        default: nil
        }
    }

    /// Does what a command does to the list: whether the list takes it (the text view then
    /// doesn't run it), and what's left for its owner to carry out, `.pick` or `.close` (nil when
    /// moving the highlight was all). Return with nothing to pick isn't taken, so it does what it
    /// would without the list; nor is any command the list doesn't know. Tab with nothing to pick
    /// and ⇧Tab always are taken as `.closeAndPass`: the list closes and the key goes on.
    public func perform(_ command: Selector) -> (taken: Bool, action: Action?) {
        guard let action = Self.action(for: command) else { return (false, nil) }
        switch action {
        case .moveUp: moveHighlight(by: -1)
        case .moveDown: moveHighlight(by: 1)
        case .pageUp: moveHighlight(by: -metrics.rowsShown)
        case .pageDown: moveHighlight(by: metrics.rowsShown)
        case .pick:
            let isTab = command == #selector(NSResponder.insertTab(_:))
            // Return in a list that picks only actions passes a row of words on to the text, as though nothing were listed.
            if !isTab, returnPicks == .actionsOnly, highlightedItem?.isAction != true { return (false, nil) }
            if highlightedItem != nil { return (true, .pick) }
            return isTab ? (true, .closeAndPass) : (false, nil)
        case .closeAndPass: return (true, .closeAndPass)
        case .close: return (true, .close)
        }
        return (true, nil)
    }
}
