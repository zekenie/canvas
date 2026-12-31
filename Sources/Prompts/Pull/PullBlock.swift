import AppKit
import Canvas
import Formulas
import FullPage
import Mentions
import Selection

/// One line of a pull on a card, by where it stands: what's pressed, and what the keys are on.
public struct PulledRow: Hashable, Sendable {
    let pull: String
    let index: Int
}

/// A pull's lines on a page, the first of them: purple, since they aren't typed; in a sentence, words that flow with it, commas between. The line
/// pointed at, or whose note is, is darker; a line the folder changed is amber; of one that would run a command, that's said under them.
@MainActor
struct PulledRows {
    private struct Row {
        let text: NSAttributedString
        let from: ShapeID?
        let height: CGFloat
        /// Of its height, what's over a card pulled in whole under another.
        var gap: CGFloat = 0
        var isChanged = false, isNew = false
    }

    private let rows: [Row]
    private let more: String?
    private let quiet: String?
    private let captions: [(String, NSColor)]
    private let size: CGSize
    /// In a sentence, the words as they flow.
    private let words: FlowedSentence?
    private var isInline: Bool { words != nil }
    /// Of one note's words: the note, or the frame of them.
    private let use: NoteUse?
    /// What it's called.
    private let name: String
    /// The note has nothing to say, so its name is shown, faint.
    private let isUnsaid: Bool
    /// The purple, and each row's band of it, the first and the last out to its edges: what's lit, and what's pressed.
    private let fill: CGRect
    private let bands: [CGRect]

    init(_ marker: PullMarker, of page: ShapeRecord<SkillFile>, reading: PageReading, width: CGFloat) {
        let isInline = marker.line == nil
        use = page.pullFormula(marker.id).flatMap(NoteUse.init)
        name = reading.names[marker.id] ?? use?.name ?? ""
        let answer = reading.pulls[marker.id]
        // Of a note that's empty, or was when it was deleted, there's only its name to show.
        switch answer {
        case .nothing(let words): isUnsaid = use != nil && words.hasPrefix("{{")
        case .mistake(_, let last): isUnsaid = use != nil && last.allSatisfy(\.text.isEmpty)
        default: isUnsaid = false
        }
        let changed = reading.notice?.pull.flatMap { $0.pull == marker.id ? $0 : nil }
        let lines = changed.map { change in change.lines.map { PulledLine($0) } } ?? answer?.lines ?? []
        // Words the folder has in their place show while they're asked about.
        let said = answer.quiet(name: use == nil ? nil : name), quiet = said == PullWords.reading && !lines.isEmpty ? nil : said
        var captions: [(String, NSColor)] = []
        if changed == nil, Self.isHeldBack(marker.id, in: page.props.text, saying: { reading.pulls[$0]?.lines ?? [] }) { captions.append((PullStyle.leftOut, PageStyle.red)) }
        if case .mistake(let message, _) = answer { captions.append((message, PageStyle.red)) }
        self.captions = captions
        guard !isInline else {
            let text = Self.sentence(lines, or: quiet ?? PullWords.none, color: isUnsaid ? PageStyle.pulledFaintInk : PageStyle.quiet)
            size = CGSize(width: min(width, ceil(text.size().width) + PullStyle.inlineInset * 2), height: PageStyle.lineHeight)
            words = FlowedSentence(text, width: width)
            rows = [Row(text: text, from: lines.count == 1 ? lines[0].source : nil, height: size.height, isChanged: changed?.changed.isEmpty == false)]
            (more, self.quiet) = (nil, nil)
            // Round the words as they sit in their line, low in it: down to its foot, and clear of the line above. Each line they're on
            // has its own (`PageBlock.part`).
            fill = CGRect(x: 0, y: PageStyle.inlineGap, width: size.width, height: size.height - PageStyle.inlineGap)
            bands = [fill]
            return
        }
        words = nil
        var rows: [Row] = [], shown = 0, unshown = 0
        for (index, line) in lines.enumerated() {
            let texts = line.text.components(separatedBy: .newlines)
            let room = reading.isWhole ? texts.count : max(0, PullStyle.shownLines - shown)
            unshown += max(0, texts.count - room)
            guard room > 0 else { continue }
            shown += min(room, texts.count)
            let text = Self.text(texts.prefix(room))
            let height = ceil(text.boundingRect(with: CGSize(width: max(1, width - PullStyle.inset * 2), height: .greatestFiniteMagnitude),
                                                options: .usesLineFragmentOrigin).height)
            let gap = !rows.isEmpty && line.text.hasPrefix("### ") ? PullStyle.cardGap : 0
            rows.append(Row(text: text, from: line.source, height: max(PageStyle.lineHeight, height) + gap, gap: gap, isChanged: changed?.changed.contains(index) == true,
                            isNew: line.source.map(reading.joined.contains) == true))
        }
        self.rows = rows
        more = unshown > 0 ? PullStyle.more(unshown) : nil
        self.quiet = quiet
        let words = rows.reduce(0) { $0 + $1.height } + (quiet == nil ? 0 : PageStyle.lineHeight)
        fill = words > 0 ? CGRect(x: 0, y: PullStyle.blockMargin, width: width, height: PullStyle.blockTop + words + PullStyle.blockBottom) : .zero
        var bands: [CGRect] = [], y = fill.minY + PullStyle.blockTop
        for (index, row) in rows.enumerated() {
            let top = index == 0 ? fill.minY : y + row.gap, bottom = index == rows.count - 1 && quiet == nil ? fill.maxY : y + row.height
            bands.append(CGRect(x: 0, y: top, width: width, height: bottom - top))
            y += row.height
        }
        self.bands = bands
        let under = (more == nil ? 0 : PageStyle.lineHeight) + (captions.isEmpty ? 0 : PullStyle.captionGap + CGFloat(captions.count) * PageStyle.captionHeight)
        size = CGSize(width: width, height: max(PageStyle.lineHeight, fill.maxY + under))
    }

    /// Values in a sentence as they're written into it, or what's said for none.
    private static func sentence(_ lines: [PulledLine], or quiet: String, color: NSColor) -> NSAttributedString {
        guard !lines.isEmpty else { return PageSheet.string(quiet, color, PageStyle.body, lineHeight: PageStyle.lineHeight) }
        let result = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            if index > 0 { result.append(text([", "])) }
            // A value's own lines run together.
            result.append(text([line.text.components(separatedBy: .newlines).joined(separator: " ")]))
        }
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = PageStyle.lineHeight
        style.maximumLineHeight = PageStyle.lineHeight
        style.lineBreakMode = .byTruncatingTail
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func inked(_ text: NSAttributedString) -> NSAttributedString {
        let inked = NSMutableAttributedString(attributedString: text)
        inked.addAttribute(.foregroundColor, value: PageStyle.ink, range: NSRange(location: 0, length: inked.length))
        return inked
    }

    /// Whether there's a line of a pull's the folder won't be given.
    static func isHeldBack(_ pull: String, in page: String, saying lines: (_ pull: String) -> [PulledLine]) -> Bool {
        CommandGuard.write(page) { lines($0.id).map(\.text) }.leftOut.contains { $0.pull == pull }
    }

    /// A line as it reads: a list item's words hang past its dash, a note's heading is bold.
    private static func text(_ lines: ArraySlice<String>) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (number, line) in lines.enumerated() {
            if number > 0 { result.append(NSAttributedString(string: "\n")) }
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = PageStyle.lineHeight
            style.maximumLineHeight = PageStyle.lineHeight
            let isItem = line.hasPrefix("- "), marks = line.prefix { $0 == "#" }.count, isHeading = marks > 0 && line.dropFirst(marks).first == " "
            if isItem { style.headIndent = PageStyler.width(of: "- ") }
            var attributes: [NSAttributedString.Key: Any] = [.font: PageStyle.body, .foregroundColor: PageStyle.ink, .paragraphStyle: style]
            if isHeading { attributes[.font] = NSFont.systemFont(ofSize: PageStyle.body.pointSize, weight: .semibold) }
            let added = NSMutableAttributedString(string: line, attributes: attributes)
            if isItem || isHeading { added.addAttribute(.foregroundColor, value: PageStyle.quiet, range: NSRange(location: 0, length: isItem ? 1 : marks)) }
            result.append(added)
        }
        return result
    }

    /// Two blocks draw the same in one editor, on one page: what's lit and what's open are theirs.
    private struct Key: Hashable {
        let owner: UUID
        let page: ShapeID
        let words: [String]
    }

    /// `owner` tells one editor's blocks from another's, as lines laid out are kept for all of them.
    func block(_ pull: String, editor: CanvasEditor, owner: UUID, page: ShapeID) -> PageBlock {
        func press(_ index: Int, _ title: String, from: ShapeID?, rect: CGRect) -> CardPress {
            var press = CardPress(PulledRow(pull: pull, index: index), said(title, in: editor), rect: rect,
                                  lights: (from ?? use?.note).flatMap(editor.onBoard)) { $0.pressPull(pull, of: page) }
            if let note = from ?? use?.note, use != nil, editor.file.record(note) != nil { press.doublePress = { $0.goToNote(note) } }
            return press
        }
        var presses = zip(rows, bands).enumerated().map { index, row in press(index, row.0.text.string, from: row.0.from, rect: row.1) }
        if rows.isEmpty { presses.append(press(0, quiet ?? captions.first?.0 ?? PullStyle.pulled, from: nil, rect: CGRect(origin: .zero, size: size))) }
        // "+4 more": they're all on the file's full page.
        if let more {
            presses.append(CardPress("\(pull) more", more, rect: CGRect(x: 0, y: fill.maxY, width: size.width, height: PageStyle.lineHeight)) {
                _ = $0.openPage(page, at: AnyHashable(PullPlace(pull: pull)))
            })
        }
        var key = rows.map { "\($0.text.string)\($0.isChanged)\($0.isNew)\($0.from?.rawValue.uuidString ?? "")" } + [more ?? "", quiet ?? "", "\(isUnsaid)"] + captions.map(\.0)
        // Where a word wider than its column is broken follows the column.
        if let words { key += words.widths.map { "\($0)" } }
        let cell = FormulaCell(page, PullMarker.slot(pull))
        var block = PageBlock(key: Key(owner: owner, page: page, words: key), size: size, face: fill.isEmpty ? nil : fill, caption: isInline ? captions.first?.0 : nil, presses: presses) { [self, weak editor] rect in
            guard let editor else { return }
            draw(in: rect, of: page, editor: editor, isOpen: editor.formulaLight?.writing?.cell == cell)
        }
        if let words {
            block.flow = PageFlow(widths: words.widths, breadth: words.breadth) { [self, weak editor] part, rect in
                guard let editor else { return }
                draw(part, of: words, in: rect, on: page, editor: editor, isOpen: editor.formulaLight?.writing?.cell == cell)
            }
        }
        return block
    }

    /// What VoiceOver says of a note's words: them, and whose they are.
    private func said(_ words: String, in editor: CanvasEditor) -> String {
        guard let use else { return words }
        guard let note = editor.file.record(use.note) else { return "\(words), \(PullStyle.deleted(name, last: words))" }
        let kind = editor.registry.isContainer(note) ? "frame" : "note"
        guard !isUnsaid else { return "\(use.field.map { "\(name) \($0)" } ?? name), empty \(kind)" }
        return "\(words), from \(use.field.map { "\(name) \($0)" } ?? name), \(kind)"
    }

    private func draw(in rect: CGRect, of page: ShapeID, editor: CanvasEditor, isOpen: Bool) {
        func round(_ rect: CGRect) -> NSBezierPath { NSBezierPath(roundedRect: rect, xRadius: PullStyle.radius, yRadius: PullStyle.radius) }
        let fill = CGRect(x: rect.minX, y: rect.minY + self.fill.minY, width: rect.width, height: self.fill.height)
        var isDeep = false
        if !fill.isEmpty {
            NSGraphicsContext.saveGraphicsState()
            round(fill).addClip()
            (isUnsaid ? PageStyle.pulledFaintFill : PageStyle.pulledFill).setFill()
            fill.fill(using: .sourceOver)
            for (row, band) in zip(rows, bands) {
                let band = CGRect(x: rect.minX, y: rect.minY + band.minY, width: rect.width, height: band.height)
                if tint(row, band, on: page, editor: editor) { isDeep = true }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        var y = fill.minY + PullStyle.blockTop
        for row in rows {
            let frame = CGRect(x: rect.minX, y: y + row.gap, width: rect.width, height: row.height - row.gap).insetBy(dx: PullStyle.inset, dy: 0)
            // A dim name on the deeper purple couldn't be read.
            (isUnsaid && isDeep ? Self.inked(row.text) : row.text).draw(with: frame, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            y += row.height
        }
        if let quiet {
            line(quiet, isUnsaid ? PageStyle.pulledFaintInk : PageStyle.quiet, PageStyle.body, at: y, in: rect)
        }
        if isOpen, !fill.isEmpty {
            FormulaMarkLook.color.setStroke()
            round(fill.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
        // What's said of them is under the purple.
        y = rect.minY + self.fill.maxY
        if let more {
            line(more, PageStyle.pulledInk, PageStyle.body, at: y, in: rect)
            y += PageStyle.lineHeight
        }
        y += PullStyle.captionGap
        for (words, color) in captions {
            line(words, color, PageStyle.caption, at: y, in: rect)
            y += PageStyle.captionHeight
        }
    }

    /// One line's part of words in a sentence, `rect` a line tall: their purple, round where they start and where they end and cut
    /// straight where a line breaks them, and the words on it.
    private func draw(_ part: PageFlow.Part, of words: FlowedSentence, in rect: CGRect, on page: ShapeID, editor: CanvasEditor, isOpen: Bool) {
        guard let row = rows.first else { return }
        let fill = CGRect(x: rect.minX, y: rect.minY + PageStyle.inlineGap, width: rect.width, height: rect.height - PageStyle.inlineGap)
        let radius = PageStyle.blockRadius
        // A side a line breaks them at is out of sight, its corners with it.
        func round(_ rect: CGRect) -> NSBezierPath {
            var path = rect
            if !part.isFirst { (path.origin.x, path.size.width) = (path.minX - radius * 2, path.width + radius * 2) }
            if !part.isLast { path.size.width += radius * 2 }
            return NSBezierPath(roundedRect: path, xRadius: radius, yRadius: radius)
        }
        NSGraphicsContext.saveGraphicsState()
        fill.clip()
        round(fill).addClip()
        (isUnsaid ? PageStyle.pulledFaintFill : PageStyle.pulledFill).setFill()
        fill.fill(using: .sourceOver)
        let isDeep = tint(row, fill, on: page, editor: editor)
        if isOpen {
            FormulaMarkLook.color.setStroke()
            round(fill.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let said = words.said(part)
        // Wide enough that it's never broken again, with no room to stand anywhere but at its start.
        (isUnsaid && isDeep ? Self.inked(said) : said).draw(with: CGRect(x: rect.minX + (part.isFirst ? PullStyle.inlineInset : 0), y: rect.minY,
                                                                         width: ceil(said.size().width) + 1, height: rect.height),
                                                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Over its purple, what a line of it is now: new or changed by the folder, or lit, which it says.
    private func tint(_ row: Row, _ band: CGRect, on page: ShapeID, editor: CanvasEditor) -> Bool {
        let pointed = editor.pointedShapes
        let isLit = [row.from, use?.note].contains { note in note.map { editor.isPointed($0, in: pointed) } == true }
            || use.map { editor.service(NoteDrag.self)?.takes($0.note, on: page) == true } == true
        if row.isNew || row.isChanged {
            // Green or amber in place of the purple, not over it, and the green deeper where it's lit: the pointer is on its note as it joins.
            PromptStyle.paper.setFill()
            band.fill()
            (row.isChanged ? PullStyle.changedFill : PageStyle.newFill).setFill()
            band.fill(using: .sourceOver)
            if isLit, !row.isChanged { band.fill(using: .sourceOver) }
        } else if isLit {
            PullStyle.litFill.setFill()
            band.fill(using: .sourceOver)
            return true
        }
        return false
    }

    private func line(_ words: String, _ color: NSColor, _ font: NSFont, at y: CGFloat, in rect: CGRect) {
        PageSheet.string(words, color, font).draw(with: CGRect(x: rect.minX + PullStyle.inset, y: y + 1, width: rect.width - PullStyle.inset * 2, height: PageStyle.lineHeight),
                                                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// Words in a sentence as they flow: which character holds which of them, and how wide each is.
@MainActor
struct FlowedSentence {
    /// Each character's words of `text`: a word and the space after it, or nothing.
    private let ranges: [NSRange?]
    let widths: [CGFloat]
    private let text: NSAttributedString

    /// `width` is its column, which a word too wide for it is broken at.
    init(_ text: NSAttributedString, width: CGFloat) {
        self.text = text
        let inset = PullStyle.inlineInset
        func wide(_ range: NSRange) -> CGFloat { text.attributedSubstring(from: range).size().width }
        var words: [NSRange] = [], start = 0
        for word in MentionPieces.words(of: text.string) {
            var rest = NSRange(location: start, length: word.utf16.count)
            start = NSMaxRange(rest)
            while rest.length > 1, wide(rest) > width - inset * 2 {
                let part = text.attributedSubstring(from: rest), string = part.string as NSString
                let fits = CTTypesetterSuggestClusterBreak(CTTypesetterCreateWithAttributedString(part), 0, Double(max(1, width - inset * 2)))
                let cut = max(fits, string.rangeOfComposedCharacterSequence(at: 0).length)
                guard cut < rest.length else { break }
                words.append(NSRange(location: rest.location, length: cut))
                rest = NSRange(location: rest.location + cut, length: rest.length - cut)
            }
            words.append(rest)
        }
        while words.count > PullStyle.flowCharacters {
            let shortest = words.indices.dropLast().min { words[$0].length + words[$0 + 1].length < words[$1].length + words[$1 + 1].length } ?? 0
            words[shortest] = NSUnionRange(words[shortest], words.remove(at: shortest + 1))
        }
        var each = words.map(wide)
        // All on one line they take what one run of them does, so what follows them is where it was.
        each[0] += inset
        each[each.count - 1] = ceil(text.size().width) + inset * 2 - each.dropLast().reduce(0, +)
        // The characters with no word go after the first: a mark before the words stays with the first of them, and one after with the last,
        // as no line breaks between a word's character and its mark. One word alone keeps them before it.
        let spare = PullStyle.flowCharacters - words.count, at = words.count > 1 ? 1 : 0
        var ranges: [NSRange?] = words.map { $0 }, widths = each
        ranges.insert(contentsOf: repeatElement(nil, count: spare), at: at)
        widths.insert(contentsOf: repeatElement(0, count: spare), at: at)
        (self.ranges, self.widths) = (ranges, widths)
    }

    /// The words a line's part has, to the last one's letters.
    func said(_ part: PageFlow.Part) -> NSAttributedString {
        let held = ranges[part.characters].compactMap { $0 }
        guard let first = held.first, let last = held.last else { return NSAttributedString() }
        var range = NSUnionRange(first, last)
        let string = text.string as NSString
        while range.length > 0, CharacterSet.whitespaces.contains(Unicode.Scalar(string.character(at: NSMaxRange(range) - 1)) ?? "x") { range.length -= 1 }
        return text.attributedSubstring(from: range)
    }

    func breadth(_ part: PageFlow.Part) -> CGFloat {
        ceil(said(part).size().width) + (part.isFirst ? PullStyle.inlineInset : 0) + (part.isLast ? PullStyle.inlineInset : 0)
    }
}
