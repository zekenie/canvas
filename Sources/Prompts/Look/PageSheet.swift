import AppKit
import Canvas
import Titles

/// A file's card, composed: what's drawn under its words, the lines of its words and where each is, and what of it can be pressed. The card
/// draws all of it; while it's typed in, the editor's text views stand where the lines of their slots are and the card draws the rest.
/// Coordinates are from the card's corner, in world units.
@MainActor
struct PageSheet {
    enum Field: Hashable {
        case name, description
        case other(String)

        var key: String {
            switch self {
            case .name: "name"
            case .description: "description"
            case .other(let key): key
            }
        }
    }

    /// A run of lines that's typed in as one.
    enum Slot: Hashable {
        case field(Field)
        case chunk(PageChunk)
    }

    /// What a sheet is of: the card's record and what's read with it.
    struct Source: Equatable {
        /// Whose it is, for what another part says of it.
        var page: ShapeID
        var text: String
        /// `SKILL.md`, whose front matter is fields.
        var isMain: Bool
        /// No file's: a link in it goes nowhere, and what Claude Code runs in a skill it doesn't here.
        var isOnlyWords = false
        /// Its path, which a card of one line says.
        var name = ""
        var fold = FileFold.card
        var open: [String] = []
        var links: [PageLink] = []
        var asset: FileAsset?
        var reading = PageReading()
        var width: CGFloat

        /// Byte for byte: two spellings of one word are two sources, as their offsets differ.
        static func == (a: Source, b: Source) -> Bool {
            a.page == b.page && a.width == b.width && a.fold == b.fold && a.name == b.name && a.isMain == b.isMain && a.isOnlyWords == b.isOnlyWords && PageSheet.isSameBytes(a.text, b.text)
                && a.open == b.open && a.links == b.links && a.asset == b.asset && a.reading == b.reading
        }
    }

    enum Mark {
        case fill(CGRect, NSColor, radius: CGFloat)
        /// A dashed line round room that's still to be filled.
        case dashed(CGRect, NSColor, radius: CGFloat)
        case text(NSAttributedString, CGRect)
        case chevron(CGRect, isOpen: Bool)
        case picture(NSImage, CGRect)
    }

    struct Line {
        /// Its line of the source; nil for a field's value.
        let index: Int?
        let slot: Slot?
        let line: PageLine
        let origin: CGPoint
        let width: CGFloat
        let height: CGFloat
        /// Laid out in the appearance it's asked for in: a sheet is composed once and drawn in either.
        @MainActor var laid: LaidLine { PageLayout.laid(line, width: width) }

        /// Where what's shown for a range of its source is: a rect for each row it's on.
        @MainActor func rects(of range: Range<Int>) -> [CGRect] {
            laid.rects(line.shown(range.lowerBound)..<line.shown(range.upperBound)).map { $0.offsetBy(dx: origin.x, dy: origin.y) }
        }
    }

    struct SlotFrame {
        var rect: CGRect
        var lines: [PageLine]
    }

    /// A heading of a folded page: pressed, it opens or closes.
    struct Heading {
        let index: Int
        let anchor: String
        let title: String
        let isOpen: Bool
        let rect: CGRect
        /// What VoiceOver says of it.
        var spoken: String { "\(title), \(isOpen ? "expanded" : "collapsed")" }
    }

    private(set) var marks: [Mark] = []
    private(set) var lines: [Line] = []
    private(set) var slots: [Slot: SlotFrame] = [:]
    /// The fields in the order they're walked.
    private(set) var fields: [Field] = []
    private(set) var headings: [Heading] = []
    /// Where "add field" is.
    private(set) var addField: CGRect?
    private(set) var isFolded = false
    /// Where "+N lines" stands, of what's above the headings, and its words.
    private(set) var more: (rect: CGRect, words: String)?
    /// The fold it's laid out as, which Find may have opened past its record's.
    private(set) var fold: FileFold = .card
    /// The line a file's name is on, for a card of one line and one opened from it.
    private(set) var nameLine: CGRect?
    /// A description cut to two lines, and where the disclosure that opens or closes it is.
    private(set) var isDescriptionCut = false
    private(set) var descriptionTurn: CGRect?
    /// What a description is kept open under, among the headings' anchors, which have no `@`.
    static let descriptionKey = "@description"
    /// What Find holds a card of one line open by, when no section of it needs to be.
    static let lineKey = "@line"
    /// What's asked or said of the file, under its words.
    private(set) var asked: (piece: CardPiece, origin: CGPoint)?
    private(set) var height: CGFloat = 0
    let width: CGFloat

    private var y = PageStyle.top

    init(_ source: Source, page record: ShapeRecord<SkillFile>? = nil, looks: PageLooks? = nil) {
        width = source.width
        // A card of one line that Find holds open is laid out as one opened from it; the full page has the whole file under a title of
        // its own, however the card is folded.
        fold = source.reading.isWhole ? .card : source.fold == .line && !source.reading.found.isEmpty ? .opened : source.fold
        if fold != .card { addName(source) }
        if fold == .line {
            // Nothing under its name.
        } else if let asset = source.asset {
            add(asset)
        } else {
            let builder = Builder(source, record: record, looks: looks)
            var body = 0
            if source.isMain, let matter = builder.matter, matter.problem == nil { add(matter, source, builder) ; body = 1 }
            else if source.isMain, builder.matter == nil { add(nil, source, builder); body = 1 }
            addBody(builder, source, underFields: body == 1)
        }
        if let notice = source.reading.notice { add(notice, of: source.page, isWhole: source.reading.isWhole) }
        height = y + PageStyle.bottom
    }

    /// Where each place a hover tells apart is (`PageRows`), from the card's corner, as wide as the card: a folded page's heading
    /// rows, each with its open section under it, and the lines before the first that name something; a page shown whole, its
    /// lines that are places, each heading with its section's lines but those. Each is as low as its letters are in it
    /// (`PageStyle.low`), so what bands one, or rings it at a light's far end, has them in its middle.
    func pointed(in file: SkillFile) -> [PartFrame] {
        guard fold != .line, file.isPage, !lines.isEmpty || !headings.isEmpty else { return [] }
        let rows = Self.rows(of: file.text)
        func across(_ top: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: 0, y: top + PageStyle.low, width: width, height: height) }
        let byLine = Dictionary(rows.rows.map { ($0.line, $0) }, uniquingKeysWith: { first, _ in first })
        if isFolded {
            let preamble = lines.compactMap { line -> PartFrame? in
                guard line.slot == .chunk(.preamble), let index = line.index, let row = byLine[index] else { return nil }
                return PartFrame(id: row.id, rect: across(line.origin.y, line.height))
            }
            return preamble + headings.map { heading in
                let body = slots[.chunk(.section(heading.index))]?.rect.maxY ?? heading.rect.maxY
                return PartFrame(id: PageRows.id(heading: heading.anchor), rect: across(heading.rect.minY, heading.rect.height),
                                 under: heading.isOpen ? max(0, body - heading.rect.maxY) : 0)
            }
        }
        var found: [(row: PageRows.Row, top: CGFloat, height: CGFloat)] = lines.compactMap { line in
            line.index.flatMap { byLine[$0] }.map { ($0, line.origin.y, line.height) }
        }
        found.sort { $0.top < $1.top }
        let end = lines.map { $0.origin.y + $0.height }.max() ?? 0
        var section: PageRows.Row?
        return found.indices.flatMap { at -> [PartFrame] in
            let (row, top, height) = found[at]
            let rest = max(0, (at + 1 < found.count ? found[at + 1].top : end) - top - height)
            if row.heading != nil { section = row }
            guard row.heading == nil, let section, rest > 0 else { return [PartFrame(id: row.id, rect: across(top, height), under: row.heading == nil ? 0 : rest)] }
            // What follows a line that is a place of its own is the section's still. Its heading is the first of its frames, so where it is.
            return [PartFrame(id: row.id, rect: across(top, height)), PartFrame(id: section.id, rect: across(top + height, rest))]
        }
    }

    /// The same `by` further down: an answer's, from its card's corner.
    func moved(down by: CGFloat) -> PageSheet {
        func down(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: 0, dy: by) }
        var sheet = self
        sheet.marks = marks.map { mark in
            switch mark {
            case .fill(let rect, let color, let radius): .fill(down(rect), color, radius: radius)
            case .dashed(let rect, let color, let radius): .dashed(down(rect), color, radius: radius)
            case .text(let words, let rect): .text(words, down(rect))
            case .chevron(let rect, let isOpen): .chevron(down(rect), isOpen: isOpen)
            case .picture(let picture, let rect): .picture(picture, down(rect))
            }
        }
        sheet.lines = lines.map { Line(index: $0.index, slot: $0.slot, line: $0.line, origin: CGPoint(x: $0.origin.x, y: $0.origin.y + by), width: $0.width, height: $0.height) }
        sheet.slots = slots.mapValues { SlotFrame(rect: down($0.rect), lines: $0.lines) }
        sheet.headings = headings.map { Heading(index: $0.index, anchor: $0.anchor, title: $0.title, isOpen: $0.isOpen, rect: down($0.rect)) }
        (sheet.addField, sheet.nameLine, sheet.descriptionTurn) = (addField.map(down), nameLine.map(down), descriptionTurn.map(down))
        sheet.more = more.map { (down($0.rect), $0.words) }
        sheet.asked = asked.map { ($0.piece, CGPoint(x: $0.origin.x, y: $0.origin.y + by)) }
        sheet.height += by
        return sheet
    }

    /// How far under the card's top the middle of its first line's letters is.
    var entry: CGFloat {
        if let nameLine { return nameLine.midY + PageStyle.low }
        guard slots[.field(.name)] == nil, let first = lines.first else { return PageStyle.top + PageStyle.lineHeight / 2 + PageStyle.low }
        let font = PageStyler.font(of: first.line)
        return first.origin.y + PageStyler.lineHeight(of: first.line.role) + font.descender - font.capHeight / 2
    }

    var inner: CGFloat { max(1, width - PageStyle.side * 2) }

    /// A file's name on its card, and how long it is across from it.
    private mutating func addName(_ source: Source) {
        let count = source.asset.map { ByteCountFormatter.string(fromByteCount: Int64($0.size), countStyle: .file) }
            ?? Self.tokenText(PageCost.tokens(of: source.text, isMain: source.isMain, pulls: source.reading.pulls))
        let line = CGRect(x: PageStyle.side + PageStyle.nameIndent, y: PageStyle.lineTop, width: max(1, inner - PageStyle.nameIndent), height: PageStyle.lineHeight)
        marks.append(.chevron(CGRect(x: PageStyle.side - 2, y: line.minY, width: PageStyle.chevronWidth, height: line.height), isOpen: fold == .opened))
        let taken = Self.size(of: count, PageStyle.tokens).width + PageStyle.keyGap
        marks.append(.text(Self.string(count, PageStyle.quiet, PageStyle.tokens, trailing: true, lineHeight: line.height), line))
        words(source.name, PageStyle.ink, PageStyle.name, CGRect(x: line.minX, y: line.minY, width: max(1, line.width - taken), height: line.height))
        nameLine = CGRect(x: 0, y: 0, width: width, height: line.maxY + PageStyle.lineTop)
        y = line.maxY + PageStyle.lineTop
        if fold == .line { y -= PageStyle.bottom }
    }

    private func isOpen(_ anchor: String, _ source: Source) -> Bool { source.open.contains(anchor) != source.reading.turned.contains(anchor) }

    /// A question passes, so a card is no taller for it, and nothing of its skill is moved or cut: it hangs over what's under it, past the
    /// card's foot where it must. The whole file (the full page) has no skill to cut and nowhere to hang from, so it makes room.
    private mutating func add(_ notice: CardNotice, of page: ShapeID, isWhole: Bool) {
        let choose: @MainActor (CardNotice.Choice.ID, CanvasEditor) -> Void = { choice, editor in editor.promptBoard?.choose(choice, of: page) }
        // What's asked of words changed in the folder is under them, over what follows; anything else is at the card's foot.
        if let id = notice.pull?.pull, let block = blocks.last(where: { $0.id == id }) {
            let words = block.block.face?.offsetBy(dx: block.rect.minX, dy: block.rect.minY) ?? block.rect
            let piece = CardPiece.question(notice, width: min(PromptStyle.questionWidth, inner), choose: choose)
            let left = min(words.minX, width - PageStyle.side - piece.size.width)
            asked = (piece, CGPoint(x: max(PageStyle.side, left), y: words.maxY + PromptStyle.pieceGap))
            if isWhole { y = max(y, words.maxY + PromptStyle.pieceGap + piece.size.height) }
            return
        }
        let isHung = !isWhole && !notice.choices.isEmpty
        let piece = notice.choices.isEmpty ? CardPiece.notice(notice, width: inner, choose: choose)
            : CardPiece.question(notice, width: isHung ? min(PromptStyle.questionWidth, inner) : inner, isInCard: !isHung, choose: choose)
        asked = (piece, CGPoint(x: PageStyle.side, y: y + PromptStyle.pieceGap))
        if !isHung { y += PromptStyle.pieceGap + piece.size.height }
    }

    // MARK: Fields

    private mutating func add(_ matter: FrontMatter?, _ source: Source, _ builder: Builder) {
        let name = matter?.name ?? "", description = matter?.description ?? "", said = builder.said(description)
        addRow(.name, value: name, isOneValue: true, builder)
        fields.append(.description)
        label("description", at: y)
        if description.isEmpty {
            note("needed", PageStyle.quiet, at: y)
        } else if said.count >= PageStyle.descriptionCounts {
            let color = said.count > PageStyle.descriptionLimit ? PageStyle.red : PageStyle.amberInk
            note("\(Self.grouped(said.count)) / \(Self.grouped(PageStyle.descriptionLimit))", color, at: y)
        }
        let labelled = y
        y += PageStyle.rowHeight
        let value = builder.value(description, .value(isCode: false, isTrailing: false), width: inner)
        if description.isEmpty { words("What it does, and when to use it", PageStyle.faint, PageStyle.body, CGRect(x: PageStyle.side, y: y, width: inner, height: PageStyle.lineHeight)) }
        // On the full page it's all there, with nothing to open.
        let isLong = !source.reading.isWhole && !source.isOnlyWords && PageLayout.laid(value, width: inner).height > PageStyle.lineHeight * 2.5
        if isLong, !isOpen(Self.descriptionKey, source) {
            addCut(value, saying: said)
        } else {
            add([value], to: .field(.description), x: PageStyle.side, width: inner)
            if isLong {
                let after = Self.size(of: "description", PageStyle.key).width + 4
                let turn = CGRect(x: PageStyle.side + after, y: labelled + 1, width: PageStyle.chevronWidth, height: PageStyle.lineHeight)
                marks.append(.chevron(turn, isOpen: true))
                descriptionTurn = turn
            }
        }
        y += 2
        for field in matter?.fields ?? [] where field.key != "name" && field.key != "description" {
            addRow(.other(field.key), value: field.value, isOneValue: field.isOneValue, builder)
        }
        words("add field", PageStyle.faint, PageStyle.key, CGRect(x: PageStyle.side, y: y + 1, width: inner, height: PageStyle.lineHeight))
        addField = CGRect(x: PageStyle.side, y: y, width: Self.size(of: "add field", PageStyle.key).width, height: PageStyle.rowHeight)
        y += PageStyle.rowHeight + PageStyle.ruleSpace
        marks.append(.fill(CGRect(x: PageStyle.side, y: y, width: inner, height: 1), PageStyle.rule, radius: 0))
        // Letters stand low in their lines, so as far under it is nearer.
        y += 1 + PageStyle.ruleSpace - 2
    }

    /// A long description's first two lines, the second ending in "…" with its disclosure after it.
    private mutating func addCut(_ value: PageLine, saying said: String) {
        func width(_ text: String) -> CGFloat { Self.size(of: text, PageStyle.body).width }
        /// As many whole words as `room` holds, `ending` after them.
        func fitting(_ words: [Substring], _ room: CGFloat, ending: String = "") -> Int {
            var low = 0, high = words.count
            while low < high {
                let middle = (low + high + 1) / 2
                if width(words[..<middle].joined(separator: " ") + ending) <= room { low = middle } else { high = middle - 1 }
            }
            return max(1, low)
        }
        var words = said.split(separator: " ")[...]
        let first = words.isEmpty ? 0 : fitting(Array(words.prefix(200)), inner - 2)
        let top = y
        self.words(words.prefix(first).joined(separator: " "), PageStyle.ink, PageStyle.body, CGRect(x: PageStyle.side, y: y, width: inner, height: PageStyle.lineHeight))
        y += PageStyle.lineHeight
        words = words.dropFirst(first)
        let rest = Array(words.prefix(200)), room = inner - PageStyle.chevronWidth - 2
        let second = rest.isEmpty ? "…" : rest.prefix(fitting(rest, room, ending: "…")).joined(separator: " ") + "…"
        self.words(second, PageStyle.ink, PageStyle.body, CGRect(x: PageStyle.side, y: y, width: room, height: PageStyle.lineHeight))
        let turn = CGRect(x: PageStyle.side + min(room, width(second)) + 2, y: y, width: PageStyle.chevronWidth, height: PageStyle.lineHeight)
        marks.append(.chevron(turn, isOpen: false))
        descriptionTurn = turn
        y += PageStyle.lineHeight
        isDescriptionCut = true
        slots[.field(.description)] = SlotFrame(rect: CGRect(x: PageStyle.side, y: top, width: inner, height: y - top), lines: [value])
    }

    /// A key, its value across from it: what can't be written again as one value is only shown.
    private mutating func addRow(_ field: Field, value: String, isOneValue: Bool, _ builder: Builder) {
        let key = field.key, keyWidth = min(Self.size(of: key, PageStyle.key).width, inner / 2)
        label(key, at: y, width: keyWidth)
        let x = PageStyle.side + keyWidth + PageStyle.keyGap, width = max(1, self.width - PageStyle.side - x)
        guard isOneValue else {
            marks.append(.text(Self.string("…", PageStyle.faint, PageStyle.key, trailing: true), CGRect(x: x, y: y + 1, width: width, height: PageStyle.lineHeight)))
            y += PageStyle.rowHeight
            return
        }
        fields.append(field)
        if value.isEmpty { marks.append(.text(Self.string("–", PageStyle.faint, PageStyle.key, trailing: true, lineHeight: PageStyle.lineHeight), CGRect(x: x, y: y + 1, width: width, height: PageStyle.lineHeight))) }
        y += 1
        add([builder.value(value, .value(isCode: true, isTrailing: true), width: width)], to: .field(field), x: x, width: width)
        y += 1
    }

    // MARK: The page

    private mutating func addBody(_ builder: Builder, _ source: Source, underFields: Bool) {
        let editing = source.reading.editing
        let whole = builder.chunk(.whole)
        // A line opened shows its headings, however short.
        // An answer read whole, on a full page, is never folded to its headings.
        isFolded = !(source.isOnlyWords && source.reading.isWhole) && editing?.isUnfolded != true && builder.isBroken == false
            && (whole.count > PageEditing.foldsPast || fold == .opened && !builder.page.headings.isEmpty)
        guard isFolded else {
            var range = whole
            if let editing, editing.chunk == .whole { range = editing.first..<editing.first + editing.lines }
            let isEmpty = range.count == 1 && builder.isEmpty(range.lowerBound)
            if isEmpty { words(underFields ? "Write the instructions" : "Empty", PageStyle.faint, PageStyle.body, CGRect(x: PageStyle.side, y: y, width: inner, height: PageStyle.lineHeight)) }
            add(range.map { builder.line($0, width: inner) }, from: range.lowerBound, to: .chunk(.whole), x: PageStyle.side, width: inner)
            return
        }
        let page = builder.page, title = source.isOnlyWords ? nil : page.titleHeading
        let levels = page.headings.enumerated().filter { $0.offset != title }.map(\.element.level).min() ?? 1
        var preamble = builder.chunk(.preamble)
        if let editing, editing.chunk == .preamble { preamble = editing.first..<editing.first + editing.lines }
        if !preamble.isEmpty, editing?.chunk == .preamble || preamble.contains(where: { !builder.isEmpty($0) }) {
            // Typed in, it's all there; else its first few lines, all of them for a page with no heading to open.
            let shown = editing?.chunk == .preamble || source.reading.found.contains("") ? preamble.count : min(preamble.count, page.headings.isEmpty ? PageEditing.foldsPast : PageStyle.preambleLines)
            add(preamble.prefix(shown).map { builder.line($0, width: inner) }, from: preamble.lowerBound, to: .chunk(.preamble), x: PageStyle.side, width: inner)
            if shown < preamble.count {
                let said = "+\(preamble.count - shown) lines", place = CGRect(x: PageStyle.side, y: y, width: inner, height: PageStyle.captionHeight)
                words(said, PageStyle.quiet, PageStyle.caption, place)
                more = (place, said)
                y += PageStyle.captionHeight
            }
        }
        // The part being typed in is under the heading on the line before it, and holds what's typed there, headings and all.
        var covered = 0..<0
        var edited: Int?
        if let editing, case .section = editing.chunk {
            covered = editing.first..<editing.first + editing.lines
            edited = page.headings.lastIndex { builder.index(of: $0.line.lowerBound) < editing.first }
        }
        // What's typed in is open, and so is what it's under.
        let held = Set(edited.map { page.parents(of: $0) + [$0] } ?? [])
        func opened(_ index: Int) -> Bool {
            let anchor = page.headings[index].anchor
            return held.contains(index) || source.reading.found.contains(anchor) || isOpen(anchor, source)
        }
        for (index, heading) in page.headings.enumerated() where index != title && page.parents(of: index).allSatisfy(opened) {
            let line = builder.index(of: heading.line.lowerBound)
            // A heading typed into the part being typed in is one of its lines.
            if covered.contains(line) { continue }
            let isOpen = opened(index)
            let indent = CGFloat(heading.level - levels) * PageStyle.levelIndent
            let row = CGRect(x: PageStyle.side + indent, y: y, width: max(1, inner - indent), height: PageStyle.headingRow)
            let said = builder.said(heading.title)
            headings.append(Heading(index: index, anchor: heading.anchor, title: said, isOpen: isOpen, rect: row))
            marks.append(.chevron(CGRect(x: row.minX - 2, y: row.minY, width: PageStyle.chevronWidth, height: row.height), isOpen: isOpen))
            let tokens = Self.string(Self.tokenText(PageCost.tokens(of: page[heading.section], isMain: false, pulls: source.reading.pulls)), PageStyle.quiet, PageStyle.tokens, trailing: true, lineHeight: PageStyle.lineHeight)
            let taken = tokens.size().width + PageStyle.keyGap
            marks.append(.text(tokens, CGRect(x: row.minX, y: row.minY + 1, width: row.width, height: PageStyle.lineHeight)))
            let font = source.isOnlyWords ? NSFont.monospacedSystemFont(ofSize: 12, weight: isOpen ? .semibold : .regular)
                : isOpen ? NSFont.systemFont(ofSize: 13, weight: .semibold) : PageStyle.body
            words(said, PageStyle.ink, font,
                  CGRect(x: row.minX + PageStyle.chevronWidth, y: row.minY + 1, width: max(1, row.width - PageStyle.chevronWidth - taken), height: PageStyle.lineHeight))
            y += PageStyle.headingRow
            guard isOpen else { continue }
            let range = index == edited ? covered : builder.chunk(.section(index))
            let column = max(1, row.width - PageStyle.chevronWidth)
            let slot = Slot.chunk(index == edited ? editing!.chunk : .section(index))
            // Typed in, a section with nothing in it has a line to type on that the source hasn't.
            let isLineless = index == edited && range.isEmpty
            add(isLineless ? [PageLine(role: .text(.blank), text: "")] : range.map { builder.line($0, width: column) }, from: isLineless ? nil : range.lowerBound,
                to: slot, x: row.minX + PageStyle.chevronWidth, width: column)
        }
    }

    private mutating func add(_ asset: FileAsset) {
        if let data = asset.data, let picture = NSImage(data: data), picture.size.width > 0 {
            let scale = min(1, inner / picture.size.width, PageStyle.pictureHeight / picture.size.height)
            let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            marks.append(.picture(picture, CGRect(origin: CGPoint(x: PageStyle.side + (inner - size.width) / 2, y: y), size: size)))
            y += size.height
            return
        }
        var shown = asset.firstLines.components(separatedBy: "\n")
        if shown.last == "" { shown.removeLast() }
        guard !shown.isEmpty else {
            words(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file), PageStyle.quiet, PageStyle.code,
                  CGRect(x: PageStyle.side, y: y, width: inner, height: PageStyle.lineHeight))
            y += PageStyle.lineHeight
            return
        }
        if shown.count > PageStyle.assetLines { shown = Array(shown.prefix(PageStyle.assetLines - 1)) + ["…"] }
        for line in shown {
            marks.append(.text(Self.string(line, PageStyle.ink, PageStyle.code), CGRect(x: PageStyle.side, y: y, width: inner, height: PageStyle.lineHeight)))
            y += PageStyle.lineHeight
        }
    }

    // MARK: Lines

    private mutating func add(_ added: [PageLine], from first: Int? = nil, to slot: Slot, x: CGFloat, width: CGFloat) {
        let top = y
        var code: CGFloat?
        for (number, line) in added.enumerated() {
            let laid = PageLayout.laid(line, width: width)
            // An empty last line is as a text view has it: as tall as the line before.
            let height = number == added.count - 1 && number > 0 && line.text.isEmpty ? PageStyler.lineHeight(of: added[number - 1].role) : laid.height
            let origin = CGPoint(x: x, y: y)
            lines.append(Line(index: first.map { $0 + number }, slot: slot, line: line, origin: origin, width: width, height: height))
            decorate(line, laid, at: origin, width: width)
            // A block of code's lines are filled as one.
            let isCode = if case .text(let kind) = line.role { kind == .code || kind == .fence } else { false }
            if isCode, code == nil { code = y }
            if let top = code, !isCode || number == added.count - 1 {
                let bottom = isCode ? y + height - line.spacing : y
                marks.append(.fill(CGRect(x: x, y: top, width: width, height: bottom - top), PageStyle.codeFill, radius: PageStyle.blockRadius))
                code = nil
            }
            y += height
        }
        slots[slot] = SlotFrame(rect: CGRect(x: x, y: top, width: width, height: y - top), lines: added)
    }

    /// What a line has besides its words: where its pills and blocks are, and its caption.
    private mutating func decorate(_ line: PageLine, _ laid: LaidLine, at origin: CGPoint, width: CGFloat) {
        for blank in line.blanks {
            for box in laid.boxes(of: blank, on: line) {
                marks.append(.dashed(box.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0.5, dy: 0.5), PageStyle.blankLine, radius: PageStyle.blockRadius))
            }
        }
        if line.isNew { marks.append(.fill(CGRect(x: 0, y: origin.y, width: self.width, height: laid.height - line.spacing), PageStyle.newFill, radius: 0)) }
        if let caption = line.caption {
            let isWrong = if case .raw = line.role { true } else { line.blocks.contains { $0.block.caption == caption } }
            let color = isWrong ? PageStyle.red : PageStyle.amberInk
            // What's said of words in a sentence stands under them, where there's room for it.
            let said = line.blocks.first { $0.block.caption == caption }.flatMap { lines.last?.rects(of: $0.range).first?.minX }
            let x = said.map { max(origin.x, min($0 + PageStyle.captionInset, origin.x + width - Self.size(of: caption, PageStyle.caption).width)) } ?? origin.x
            words(caption, color, PageStyle.caption, CGRect(x: x, y: origin.y + laid.height - line.spacing + 1, width: origin.x + width - x, height: line.spacing))
        }
    }

    /// Where the pills are: asked when a press or a key looks, not at every composing.
    var pills: [(rect: CGRect, rows: [CGRect], pill: PagePill)] {
        lines.flatMap { line in
            line.line.pills.compactMap { pill in
                let rows = line.rects(of: pill.range)
                return rows.first.map { (rect: rows.dropFirst().reduce($0) { $0.union($1) }, rows: rows, pill: pill.pill) }
            }
        }
    }

    /// Where each pull stands, a rect a line it's on.
    var blocks: [(rect: CGRect, id: String, block: PageBlock)] {
        lines.flatMap { line in
            line.line.blocks.flatMap { block -> [(rect: CGRect, id: String, block: PageBlock)] in
                guard block.block.flow != nil else { return line.rects(of: block.range).map { (rect: $0, id: block.id, block: block.block) } }
                // By where they start: a line laid out before is kept, with the flows it was laid with.
                let start = line.line.shown(block.range.lowerBound)
                return line.laid.flowed.filter { $0.start == start }.map { part in
                    let rect = part.rect.offsetBy(dx: line.origin.x, dy: line.origin.y)
                    return (rect: rect, id: block.id, block: block.block.part(at: rect))
                }
            }
        }
    }

    /// What of its pulls is pressed, from the card's corner: one thing each, however many lines it's on.
    var blockPresses: [CardPress] {
        var presses: [CardPress] = [], places: [AnyHashable: Int] = [:]
        for block in blocks {
            for press in block.block.presses.map({ $0.moved(by: block.rect.origin) }) {
                guard let at = places[AnyHashable(press.id)] else {
                    places[AnyHashable(press.id)] = presses.count
                    presses.append(press)
                    continue
                }
                presses[at].rows = (presses[at].rows.isEmpty ? [presses[at].rect] : presses[at].rows) + [press.rect]
                presses[at].rect = presses[at].rect.union(press.rect)
            }
        }
        return presses
    }

    private mutating func label(_ key: String, at y: CGFloat, width: CGFloat? = nil) {
        words(key, PageStyle.quiet, PageStyle.key, CGRect(x: PageStyle.side, y: y + 1, width: width ?? inner, height: PageStyle.lineHeight))
    }

    private mutating func note(_ text: String, _ color: NSColor, at y: CGFloat) {
        marks.append(.text(Self.string(text, color, PageStyle.tokens, trailing: true, lineHeight: PageStyle.lineHeight),
                           CGRect(x: PageStyle.side, y: y + 1, width: inner, height: PageStyle.lineHeight)))
    }

    private mutating func words(_ text: String, _ color: NSColor, _ font: NSFont, _ rect: CGRect) {
        // In a line as tall as a typed one, so a key's baseline is its value's.
        marks.append(.text(Self.string(text, color, font, lineHeight: rect.height == PageStyle.lineHeight ? rect.height : nil), rect))
    }

    static func string(_ text: String, _ color: NSColor, _ font: NSFont, trailing: Bool = false, lineHeight: CGFloat? = nil) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        if let lineHeight {
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
        }
        style.lineBreakMode = .byTruncatingTail
        if trailing { style.alignment = .right }
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    static func size(of text: String, _ font: NSFont) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// "653", "1.6k".
    static func tokenText(_ count: Int) -> String {
        count < 1_000 ? "\(count)" : String(format: "%.1fk", Double(count) / 1_000)
    }

    private static func grouped(_ count: Int) -> String {
        count < 1_000 ? "\(count)" : "\(count / 1_000),\(String(format: "%03d", count % 1_000))"
    }
}

extension PageSheet {
    /// A sheet's source, read: which lines each part has, and what each line is.
    @MainActor
    struct Builder {
        let source: Source
        let page: PageText
        let matter: FrontMatter?
        let record: ShapeRecord<SkillFile>?
        let looks: PageLooks?
        private let shown: ShownPulls

        init(_ source: Source, record: ShapeRecord<SkillFile>?, looks: PageLooks?) {
            self.source = source
            self.record = record
            self.looks = looks
            shown = source.reading.shown(on: source.page)
            page = PageSheet.read(source.text)
            matter = FrontMatter(source.text)
        }

        /// Words out of a line of it as they're read: an answer's have no pulls.
        func said(_ words: String) -> String { source.isOnlyWords ? words : shown.said(words, of: source.page) }

        /// `SKILL.md` starting with what can't be read as fields.
        var isBroken: Bool { source.isMain && matter?.problem != nil }

        /// The line an offset of the source is on.
        func index(of offset: Int) -> Int {
            var low = 0, high = page.paragraphs.count - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if page.paragraphs[middle].range.lowerBound <= offset { low = middle } else { high = middle - 1 }
            }
            return low
        }

        /// The lines of a part, one at least for the whole page's.
        func chunk(_ chunk: PageChunk) -> Range<Int> {
            let part = PageEdits.chunk(chunk, of: source.text, isMain: source.isMain)
            let first = part.line
            if part.text.isEmpty { return chunk == .whole ? first..<first + 1 : first..<first }
            return first..<first + SourceLines.ranges(in: part.text as NSString).count
        }

        /// Past the source's last line, an empty one: what a part being typed in has beyond it.
        private func paragraph(_ index: Int) -> PageText.Paragraph? { page.paragraphs.indices.contains(index) ? page.paragraphs[index] : nil }

        func isEmpty(_ index: Int) -> Bool {
            guard let paragraph = paragraph(index) else { return true }
            return paragraph.kind == .blank || paragraph.range.isEmpty
        }

        private func markers(in line: String) -> [PullMarker] {
            record != nil && looks?.block != nil && line.utf8.contains(UInt8(ascii: "<")) ? PullMarker.all(in: line) : []
        }

        /// A field's value, its pulls in it as in a sentence: front matter has no line for one.
        func value(_ text: String, _ role: PageLine.Role, width: CGFloat) -> PageLine {
            var line = PageLine(role: role, text: text)
            add(markers(in: text).map(\.inSentence), to: &line, width: width)
            return line
        }

        func line(_ index: Int, width: CGFloat) -> PageLine {
            guard let paragraph = paragraph(index) else { return PageLine(role: .text(.blank), text: "") }
            var line = PageLine(role: .text(paragraph.kind), text: page.lines[index])
            line.isMono = source.isOnlyWords
            line.width = width
            let start = paragraph.range.lowerBound, end = paragraph.range.upperBound
            func within(_ range: Range<Int>) -> Range<Int> { range.lowerBound - start..<range.upperBound - start }
            func isHere(_ range: Range<Int>) -> Bool { range.lowerBound >= start && range.upperBound <= end }
            line.isNew = source.reading.newLines.contains(index)
            line.caption = source.reading.remarks.isEmpty ? nil : source.reading.remarks.first { line.text.contains($0.key) }?.value
            if isBroken, paragraph.kind == .frontMatter, let problem = matter?.problem {
                line.role = .raw(isProblem: index == problem.line - 1)
                add(markers(in: line.text).map(\.inSentence), to: &line, width: width)
                if self.paragraph(index + 1)?.kind != .frontMatter { line.caption = "Can’t read line \(problem.line)" }
                return line
            }
            line.code = Self.within(page.codeSpans, start, end).map(within)
            if source.isOnlyWords { return line }
            if let at = Self.first(page.commands, atOrAfter: start), isHere(page.commands[at]) {
                if paragraph.kind == .code {
                    line.commands = [0..<line.text.utf16.count]
                } else {
                    line.commands = PageSheet.commandRanges(in: line.text)
                }
                // Said once, under the last of a run of them.
                if at + 1 == page.commands.count || page.commands[at + 1].lowerBound > self.paragraph(index + 1)?.range.lowerBound ?? .max {
                    line.caption = "Claude Code runs this when the skill is used"
                }
            }
            let markers = markers(in: line.text)
            guard !paragraph.isCode, paragraph.kind != .frontMatter else {
                add(markers, to: &line, width: width, inset: paragraph.isCode ? PageStyle.codeInset : 0)
                return line
            }
            line.blanks = Self.within(page.blanks, start, end, \.range).map { PageText.Blank(name: $0.name, range: within($0.range)) }
            for link in Self.within(page.links, start, end, \.range) {
                let pill = record.flatMap { looks?.pill?(link, $0) } ?? PageSheet.pill(for: link, among: source.links)
                line.pills.append(PageLine.Pill(range: within(link.range), pill: pill))
            }
            for path in Self.within(page.paths, start, end, \.range) where !path.isCode {
                // A path typed by hand is a pill once it's known to go somewhere.
                guard let found = source.links.first(where: { $0.path == path.path && $0.target != nil }) else { continue }
                line.pills.append(PageLine.Pill(range: within(path.range), pill: PagePill(label: path.path, target: found.target)))
            }
            line.pills.sort { $0.range.lowerBound < $1.range.lowerBound }
            // A link with a pull in its words is words: one character can't stand for both.
            if !markers.isEmpty { line.pills.removeAll { pill in markers.contains { $0.range.overlaps(pill.range) } } }
            add(markers, to: &line, width: width)
            return line
        }

        /// What stands for a line's pulls, in the room there is up to `width`. In a sentence that's words that flow with it, broken at the
        /// column's edge.
        private func add(_ markers: [PullMarker], to line: inout PageLine, width: CGFloat, inset: CGFloat = 0) {
            guard let record, let block = looks?.block else { return }
            for marker in markers {
                let source = line.text as NSString
                func add(in room: CGFloat) -> PageBlock? {
                    guard let made = block(marker, record, self.source.reading, max(1, floor(room))) else { return nil }
                    line.blocks.append(PageLine.Block(range: marker.range, id: marker.id, block: made))
                    return made
                }
                guard marker.line == nil else {
                    let indent = marker.range.lowerBound
                    _ = add(in: width - inset * 2 - (indent == 0 ? 0 : ceil(PageStyler.width(of: source.substring(to: indent)))))
                    continue
                }
                if let caption = add(in: width - inset * 2)?.caption { line.caption = caption }
            }
        }

        /// The first of some ranges in order that starts at or after an offset.
        private static func first(_ ranges: [Range<Int>], atOrAfter offset: Int) -> Int? {
            var low = 0, high = ranges.count
            while low < high {
                let middle = (low + high) / 2
                if ranges[middle].lowerBound < offset { low = middle + 1 } else { high = middle }
            }
            return low < ranges.count ? low : nil
        }

        private static func within(_ ranges: [Range<Int>], _ start: Int, _ end: Int) -> [Range<Int>] { within(ranges, start, end, \.self) }

        /// Those of some things in the source's order that are on the line from `start` to `end`, found by halves.
        private static func within<T>(_ things: [T], _ start: Int, _ end: Int, _ range: KeyPath<T, Range<Int>>) -> [T] {
            var low = 0, high = things.count
            while low < high {
                let middle = (low + high) / 2
                if things[middle][keyPath: range].lowerBound < start { low = middle + 1 } else { high = middle }
            }
            var found: [T] = []
            while low < things.count, things[low][keyPath: range].upperBound <= end {
                found.append(things[low])
                low += 1
            }
            return found
        }
    }

    nonisolated static func isSameBytes(_ a: String, _ b: String) -> Bool {
        var a = a, b = b
        return a.withUTF8 { a in b.withUTF8 { b in a.count == b.count && (a.count == 0 || memcmp(a.baseAddress!, b.baseAddress!, a.count) == 0) } }
    }

    private static var pages: [(source: String, page: PageText)] = []

    /// A source read once, for the card, its height and the editor alike: the last few are kept.
    static func read(_ source: String) -> PageText {
        if let found = pages.lastIndex(where: { isSameBytes($0.source, source) }) { return pages[found].page }
        let page = PageText(source)
        if pages.count >= 16 { pages.removeFirst() }
        pages.append((source, page))
        return page
    }

    private static var places: [(source: String, rows: PageRows)] = []

    /// A page's places, read once too: the pointer asks for them at every point it passes on the card.
    static func rows(of source: String) -> PageRows {
        if let found = places.lastIndex(where: { isSameBytes($0.source, source) }) { return places[found].rows }
        let rows = PageRows(read(source))
        if places.count >= 16 { places.removeFirst() }
        places.append((source, rows))
        return rows
    }

    private static let command = try! NSRegularExpression(pattern: "!`[^`]+`")

    static func commandRanges(in line: String) -> [Range<Int>] {
        command.matches(in: line, range: NSRange(location: 0, length: line.utf16.count)).compactMap { Range($0.range) }
    }

    /// A link's pill as the page's record has it: its words, and missing once it's looked for and not there.
    static func pill(for link: PageText.Link, among links: [PageLink]) -> PagePill {
        let found = links.first { $0.path == link.path && $0.anchor == link.anchor }
        return PagePill(label: link.label.isEmpty ? link.path : link.label, isMissing: found != nil && found?.target == nil, target: found?.target,
                        anchor: link.anchor, path: link.path)
    }
}

extension PageSheet.Source {
    /// A file's card as its record says it, `width` wide.
    @MainActor
    init(_ record: ShapeRecord<SkillFile>, reading: PageReading?, width: CGFloat? = nil) {
        let props = record.props
        let name = record[TitleProperty.self] ?? ""
        self.init(page: record.id, text: props.text, isMain: FilePath(name)?.key == FilePath.main.key, name: name, fold: props.fold,
                  open: props.open, links: props.links, asset: props.asset, reading: reading ?? PageReading(), width: width ?? props.frame.width)
    }
}

extension PageSheet {
    /// A file's sheet, composed once for what it's of.
    static func of(_ record: ShapeRecord<SkillFile>, reading: PageReading?, looks: PageLooks?) -> PageSheet {
        let source = Source(record, reading: reading)
        guard let looks else { return PageSheet(source, page: record) }
        return looks.sheets.sheet(source) { PageSheet(source, page: record, looks: looks) }
    }
}
