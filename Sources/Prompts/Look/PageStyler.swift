import AppKit
import Canvas
import Mentions

/// One line of a page, or a field's value, as it's drawn: the source and what it's marked with. The card lays these out and the editor sets
/// its text's attributes from them, so both fall on the same pixels.
struct PageLine: Hashable {
    enum Role: Hashable {
        case text(PageText.Paragraph.Kind)
        /// A line of front matter that's read as text, since it can't be read as fields: the line that can't be.
        case raw(isProblem: Bool)
        /// A field's value.
        case value(isCode: Bool, isTrailing: Bool)
    }

    /// A link or a path drawn as a pill: where it is in the line, UTF-16.
    struct Pill: Hashable {
        let range: Range<Int>
        let pill: PagePill
        /// How many characters it's shown as: more than one where its name has words to break between.
        let length: Int

        @MainActor
        init(range: Range<Int>, pill: PagePill) {
            (self.range, self.pill) = (range, pill)
            length = MentionAttachment.length(wrapping: pill.said)
        }
    }

    /// A pull's marker.
    struct Block: Hashable {
        let range: Range<Int>
        let id: String
        let block: PageBlock

        static func == (a: Block, b: Block) -> Bool { a.range == b.range && a.id == b.id && a.block.key == b.block.key && a.block.size == b.block.size }
        func hash(into hasher: inout Hasher) {
            hasher.combine(range)
            hasher.combine(block.key)
            hasher.combine(block.size.height)
        }
    }

    var role: Role
    var text: String
    /// How wide its column is, which a long pill's name breaks to; nil for one line.
    var width: CGFloat?
    /// Set in the mono font throughout, as an answer's words are: they look like what a machine wrote.
    var isMono = false
    /// The code in the line, backticks and all.
    var code: [Range<Int>] = []
    /// What Claude Code runs of it.
    var commands: [Range<Int>] = []
    /// The `{{name}}`s no note has filled.
    var blanks: [PageText.Blank] = []
    var pills: [Pill] = []
    var blocks: [Block] = []
    /// Said under it.
    var caption: String?
    /// New from its folder.
    var isNew = false
    /// The room under it, for the caption.
    @MainActor var spacing: CGFloat { caption == nil ? 0 : PageStyle.captionHeight }

    /// What's drawn and typed in for the line: each pill and block a stand-in, of one character, a long pill's few, or those of words that flow.
    var display: String {
        guard !pills.isEmpty || !blocks.isEmpty else { return text }
        let source = text as NSString
        var display = "", at = 0
        for stand in stands {
            display += source.substring(with: NSRange(location: at, length: stand.range.lowerBound - at)) + String(repeating: "\u{FFFC}", count: stand.length)
            at = stand.range.upperBound
        }
        return display + source.substring(from: at)
    }

    /// A range of the source that's shown as something else, and how many characters that takes.
    struct Stand {
        let range: Range<Int>
        let length: Int
    }

    /// In order.
    var stands: [Stand] {
        (pills.map { Stand(range: $0.range, length: $0.length) } + blocks.map { Stand(range: $0.range, length: $0.block.flow?.widths.count ?? 1) }).sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// The source's ranges that show as something else, in order.
    var hidden: [Range<Int>] { stands.map(\.range) }

    /// Where an offset of the line's source is in what's shown: one inside a pill is after it.
    func shown(_ offset: Int) -> Int { Self.shown(offset, past: stands) }

    /// The same with `stands` at hand, for what asks of every pill of a line.
    static func shown(_ offset: Int, past stands: [Stand]) -> Int {
        var shown = offset
        for stand in stands {
            guard stand.range.lowerBound < offset else { break }
            shown -= min(offset, stand.range.upperBound) - stand.range.lowerBound - stand.length
        }
        return shown
    }
}

/// A line's attributes. The source's characters stay as they are, its marks only quieter; each pill and block is one attachment, or a few.
@MainActor
enum PageStyler {
    static func lineHeight(of role: PageLine.Role) -> CGFloat {
        if case .text(.heading(let level)) = role { PageStyle.heading(level).lineHeight } else { PageStyle.lineHeight }
    }

    static func font(of line: PageLine) -> NSFont {
        let role = line.role
        if line.isMono {
            guard case .text(.heading(let level)) = role else { return PageStyle.code }
            return NSFont.monospacedSystemFont(ofSize: PageStyle.heading(level).font.pointSize - 1, weight: .bold)
        }
        return switch role {
        case .text(.heading(let level)): PageStyle.heading(level).font
        case .text(.code), .text(.fence), .text(.frontMatter), .raw, .value(isCode: true, _): PageStyle.code
        default: PageStyle.body
        }
    }

    private struct Emphasized: Hashable {
        let font: NSFont
        let isStrong: Bool
        let isSlanted: Bool
    }

    private static var emphasized: [Emphasized: NSFont] = [:]

    private static func emphasized(_ font: NSFont, isStrong: Bool, isSlanted: Bool) -> NSFont {
        let key = Emphasized(font: font, isStrong: isStrong, isSlanted: isSlanted)
        if let made = emphasized[key] { return made }
        var made = font
        // A heading is strong already.
        if isStrong, !NSFontManager.shared.traits(of: font).contains(.boldFontMask) { made = NSFontManager.shared.convert(made, toHaveTrait: .boldFontMask) }
        if isSlanted { made = NSFontManager.shared.convert(made, toHaveTrait: .italicFontMask) }
        emphasized[key] = made
        return made
    }

    /// The attributes a line's characters have where nothing marks them, `spacing` under it: what typing on it starts with.
    static func base(_ line: PageLine) -> [NSAttributedString.Key: Any] {
        // A block makes its line as tall as it is, in whole points as every line's height is: a text view and a card put what's below
        // on the same pixels.
        let paragraph = NSMutableParagraphStyle(), height = line.blocks.reduce(lineHeight(of: line.role)) { max($0, ceil($1.block.size.height)) }
        paragraph.minimumLineHeight = height
        paragraph.maximumLineHeight = height
        paragraph.paragraphSpacing = line.spacing
        // The box round a blank that starts the line is in it.
        if line.blanks.first?.range.lowerBound == 0 { paragraph.firstLineHeadIndent = PageStyle.blankReach }
        var color = PageStyle.ink
        switch line.role {
        case .text(.item):
            if let marker = PageEdits.ListMarker(line.text) { paragraph.headIndent = width(of: (line.text as NSString).substring(to: marker.length), in: font(of: line)) }
        case .text(.code), .text(.fence):
            paragraph.firstLineHeadIndent = PageStyle.codeInset
            paragraph.headIndent = PageStyle.codeInset
            paragraph.tailIndent = -PageStyle.codeInset
            if case .text(.fence) = line.role { color = PageStyle.faint }
        case .text(.frontMatter): color = PageStyle.quiet
        case .value(_, let isTrailing):
            if isTrailing { paragraph.alignment = .right }
        default: break
        }
        return [.font: font(of: line), .foregroundColor: color, .paragraphStyle: paragraph]
    }

    /// A line as it's shown. `held` is the pill a place on it has already, for text that's typed in: each place has one of its own there, which
    /// holds whether it's selected.
    static func attributed(_ line: PageLine, held: ((MadePill, PageLine.Pill) -> MentionAttachment)? = nil) -> NSMutableAttributedString {
        let base = base(line), string = NSMutableAttributedString(string: line.display, attributes: base)
        let source = line.text as NSString, hidden = line.hidden, stands = line.stands
        func at(_ offset: Int) -> Int { PageLine.shown(offset, past: stands) }
        func set(_ attributes: [NSAttributedString.Key: Any], _ range: Range<Int>) {
            let shown = at(range.lowerBound)..<at(range.upperBound)
            guard shown.upperBound > shown.lowerBound, shown.upperBound <= string.length else { return }
            string.addAttributes(attributes, range: NSRange(shown))
        }
        switch line.role {
        case .text(.heading(let level)):
            let marks = source.range(of: "^ {0,3}#{1,6}[ \t]*", options: .regularExpression)
            if marks.location != NSNotFound {
                let size = font(of: line).pointSize
                set([.foregroundColor: PageStyle.quiet, .font: line.isMono ? NSFont.monospacedSystemFont(ofSize: size, weight: .regular) : NSFont.systemFont(ofSize: PageStyle.heading(level).font.pointSize)], 0..<NSMaxRange(marks))
            }
        case .text(.item):
            if let marker = PageEdits.ListMarker(line.text) { set([.foregroundColor: PageStyle.quiet], 0..<marker.length) }
        case .raw(let isProblem):
            if isProblem {
                set([.foregroundColor: PageStyle.red, .underlineColor: PageStyle.red,
                     .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue], 0..<source.length)
            }
        default: break
        }
        if case .text(let kind) = line.role, kind != .code, kind != .fence, kind != .frontMatter {
            let found = PageEmphasis.all(in: line.text, except: line.code + hidden)
            for span in found {
                // Slanted words inside strong ones are both.
                let isStrong = span.isStrong || found.contains { $0.isStrong && $0.range.lowerBound < span.range.lowerBound && span.range.upperBound < $0.range.upperBound }
                set([.font: emphasized(font(of: line), isStrong: isStrong, isSlanted: span.isSlanted)], span.range.lowerBound + span.marks..<span.range.upperBound - span.marks)
                set([.foregroundColor: PageStyle.quiet], span.range.lowerBound..<span.range.lowerBound + span.marks)
                set([.foregroundColor: PageStyle.quiet], span.range.upperBound - span.marks..<span.range.upperBound)
            }
            for span in line.code {
                set([.font: NSFont.monospacedSystemFont(ofSize: font(of: line).pointSize - (line.isMono ? 0 : 1), weight: .regular), .backgroundColor: PageStyle.codeFill], span)
                // Its backticks are marks.
                var ticks = 0
                while span.lowerBound + ticks < span.upperBound, source.character(at: span.lowerBound + ticks) == 0x60 { ticks += 1 }
                set([.foregroundColor: PageStyle.quiet], span.lowerBound..<span.lowerBound + ticks)
                set([.foregroundColor: PageStyle.quiet], span.upperBound - ticks..<span.upperBound)
            }
        }
        for command in line.commands { set([.backgroundColor: PageStyle.amberFill], command) }
        for blank in line.blanks { set([.foregroundColor: PageStyle.blankInk, .pageBlank: blank.name], blank.range) }
        for (place, room) in rooms(line) { string.addAttribute(.kern, value: room, range: NSRange(location: place, length: 1)) }
        let appearance = line.pills.isEmpty ? "" : NSAppearance.currentDrawing().name.rawValue
        // What a long name has to break to: its column, less what its paragraph is set in by.
        let paragraph = base[.paragraphStyle] as? NSParagraphStyle
        let room = line.width.map { $0 - (paragraph?.headIndent ?? 0) + min(0, paragraph?.tailIndent ?? 0) }
        for pill in line.pills {
            let made = MadePill(pill: pill.pill, font: font(of: line), lineHeight: lineHeight(of: line.role), width: room, appearance: appearance)
            (held?(made, pill) ?? drawn(made)).add(to: string, at: at(pill.range.lowerBound))
        }
        for block in line.blocks {
            let start = at(block.range.lowerBound)
            guard let flow = block.block.flow else {
                string.addAttribute(.attachment, value: attachment(block.block), range: NSRange(location: start, length: 1))
                continue
            }
            for index in flow.widths.indices { string.addAttribute(.attachment, value: PulledPiece(flow, at: index), range: NSRange(location: start + index, length: 1)) }
            // In their order, whichever way their paragraph is written.
            string.addAttribute(.writingDirection, value: [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.embedding.rawValue],
                                range: NSRange(location: start, length: flow.widths.count))
        }
        return string
    }

    /// The room made for the box round each blank, by where the character it's after is in what's shown.
    static func rooms(_ line: PageLine) -> [Int: CGFloat] {
        guard !line.blanks.isEmpty else { return [:] }
        let stands = line.stands
        var rooms: [Int: CGFloat] = [:]
        for blank in line.blanks {
            for end in [blank.range.lowerBound, blank.range.upperBound] where end > 0 { rooms[PageLine.shown(end, past: stands) - 1, default: 0] += PageStyle.blankRoom }
        }
        return rooms
    }

    /// Lines as they're shown in one text: what an answer's words are read in.
    static func attributed(_ lines: [PageLine]) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n", attributes: base(lines[index - 1]))) }
            text.append(attributed(line))
        }
        return text
    }

    /// What a pill is made of, its colors those of the appearance it's made in: two alike look the same.
    struct MadePill: Hashable {
        let pill: PagePill
        let font: NSFont
        let lineHeight: CGFloat
        let width: CGFloat?
        let appearance: String
    }

    private static var pills: [MadePill: MentionAttachment] = [:]
    private static let mostKept = 2_000

    /// A card's pill, as it was made before: measuring one is most of what a key costs on a line of many. None on a card is ever selected, so
    /// one stands wherever it's drawn.
    private static func drawn(_ pill: MadePill) -> MentionAttachment {
        if let made = pills[pill] { return made }
        if pills.count >= mostKept { pills = [:] }
        let made = attachment(pill.pill, font: pill.font, lineHeight: pill.lineHeight, width: pill.width)
        pills[pill] = made
        return made
    }

    static func attachment(_ pill: PagePill, font: NSFont, lineHeight: CGFloat, width: CGFloat?) -> MentionAttachment {
        // A missing one is in the kit's red, as whatever is broken is. Its colors are fixed as it's laid out.
        let style = MentionTextStyle(font: font, color: pill.isMissing ? PromptStyle.redInk : .labelColor, lineHeight: lineHeight, surface: pill.isMissing ? .shape : .neutral)
        let resolution = pill.isMissing ? MentionResolution.missing
            : .live(MentionAppearance(label: pill.label, systemImage: "doc.text", kindName: SkillFileStyle.label, detail: ""))
        return MentionAttachment(target: PartAddress(pill.target ?? ShapeID()), storedLabel: pill.said,
                                 resolution: resolution, style: style, wrappingAt: width)
    }

    static func attachment(_ block: PageBlock) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        // Under the baseline by a whole number of points, or TextKit makes the line a fraction taller than the block.
        attachment.bounds = CGRect(origin: CGPoint(x: 0, y: floor(PageStyle.body.descender)), size: block.size)
        // Drawn wherever AppKit draws it, which is on the main thread.
        let draw = block.draw
        let image = NSImage(size: block.size, flipped: true) { @Sendable rect in
            MainActor.assumeIsolated { draw(rect) }
            return true
        }
        image.cacheMode = .never
        attachment.image = image
        return attachment
    }

    private static var widths: [String: CGFloat] = [:]

    static func width(of prefix: String, in font: NSFont = PageStyle.body) -> CGFloat {
        let key = "\(font.fontName) \(prefix)"
        if let width = widths[key] { return width }
        let width = (prefix as NSString).size(withAttributes: [.font: font]).width
        widths[key] = width
        return width
    }
}

extension NSAttributedString.Key {
    /// A blank's name, on the characters of it.
    static let pageBlank = NSAttributedString.Key("com.infinitecanvas.prompts.blank")
}
