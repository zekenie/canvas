import AppKit
import Canvas
import Mentions

/// Words on a full page that are selected and copied; an answer's are typed in where they're pressed (`PageAnswerSurface`). Escape, ⌘↑ and Tab leave
/// it as its page says; where they're a turn's, the turn's keys and menu are on them.
final class ReadText: NSTextView {
    /// The half of a turn these words are: yours, or the answer of one of its runs.
    struct Turn: Equatable {
        let id: PartID
        let isBefore: Bool
        /// Nil for your words.
        let run: Int?
    }

    var leave: (@MainActor () -> Void)?
    var walk: (@MainActor (_ forward: Bool) -> Void)?
    var turn: Turn?
    /// What a key of the turn's does.
    var act: (@MainActor (Turn, TurnAct) -> Void)?
    /// The turn's menu; `selected` where some of the words are, which Copy is of.
    var offer: (@MainActor (Turn, _ selected: Bool) -> NSMenu?)?
    /// A press on them that something else takes, there: typing in an answer starts with it.
    var pressed: (@MainActor (NSEvent) -> Bool)?
    /// The answer these words were last laid from, so it isn't laid again while it says the same.
    var answer: (words: String, width: CGFloat, sheet: PageSheet)?

    convenience init() {
        self.init(frame: .zero)
        textContainer?.replaceLayoutManager(CodeGrounds(PageStyle.codeFill))
        isEditable = false
        isSelectable = true
        isRichText = false
        drawsBackground = false
        focusRingType = .none
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = false
        isVerticallyResizable = false
    }

    func show(_ words: String, font: NSFont, color: NSColor) {
        show(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color]))
    }

    /// The words as they were given: the storage holds them with its own additions, which new ones aren't to be compared with.
    private var shown = NSAttributedString()

    func show(_ words: NSAttributedString) {
        guard !shown.isEqual(to: words) else { return }
        replaceChanged(with: words)
        shown = NSAttributedString(attributedString: words)
        laid = nil
    }

    /// Puts in only the paragraphs that are other than they were, so a long text that changed at one place is laid out again from there and no
    /// sooner. What's selected stays selected where the words before its end are as they were.
    private func replaceChanged(with words: NSAttributedString) {
        guard let storage = textStorage, storage.length == shown.length, shown.length > 0, words.length > 0 else { return showKeepingSelection(words) }
        func paragraphs(_ text: NSAttributedString) -> [NSRange] {
            var ranges: [NSRange] = []
            let string = text.string as NSString
            var at = 0
            while at < string.length {
                let range = string.paragraphRange(for: NSRange(location: at, length: 0))
                ranges.append(range)
                at = NSMaxRange(range)
            }
            return ranges
        }
        let old = paragraphs(shown), new = paragraphs(words)
        func same(_ one: NSRange, _ other: NSRange) -> Bool {
            one.length == other.length && shown.attributedSubstring(from: one).isEqual(to: words.attributedSubstring(from: other))
        }
        var head = 0, tail = 0
        while head < min(old.count, new.count), same(old[head], new[head]) { head += 1 }
        while tail < min(old.count, new.count) - head, same(old[old.count - 1 - tail], new[new.count - 1 - tail]) { tail += 1 }
        let selected = selectedRange(), before = storage.string as NSString
        func start(_ ranges: [NSRange], _ index: Int, in length: Int) -> Int { index < ranges.count ? ranges[index].location : length }
        let from = start(old, head, in: storage.length), to = start(old, old.count - tail, in: storage.length)
        let taken = start(new, head, in: words.length), upTo = start(new, new.count - tail, in: words.length)
        storage.replaceCharacters(in: NSRange(location: from, length: to - from), with: words.attributedSubstring(from: NSRange(location: taken, length: upTo - taken)))
        let end = NSMaxRange(selected), now = storage.string as NSString
        let isSame = end <= min(before.length, now.length) && before.substring(to: end) == now.substring(to: end)
        setSelectedRange(isSame ? selected : NSRange())
    }

    private var laid: (width: CGFloat, height: CGFloat)?

    /// Puts it at `origin`, `width` wide; where it ends.
    func lay(_ origin: CGPoint, width: CGFloat) -> CGFloat {
        var height = laid?.width == width ? laid?.height ?? 0 : 0
        if laid?.width != width {
            // Setting it lays the whole text out again, at the same width or another.
            if textContainer?.size.width != width { textContainer?.size = CGSize(width: width, height: .greatestFiniteMagnitude) }
            if let layout = layoutManager, let textContainer {
                layout.ensureLayout(for: textContainer)
                height = ceil(layout.usedRect(for: textContainer).height)
            }
            laid = (width, height)
        }
        frame = CGRect(x: origin.x, y: origin.y, width: width, height: height)
        return frame.maxY
    }

    func mark(_ query: String) {
        guard let layout = layoutManager, let storage = textStorage else { return }
        let words = storage.string as NSString
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: words.length))
        for range in words.ranges(of: query) { layout.addTemporaryAttribute(.backgroundColor, value: FullStyle.found, forCharacterRange: range) }
    }

    /// Words with each pill as its name.
    static func plain(_ words: NSAttributedString) -> String {
        var plain = ""
        words.enumerateAttribute(.attachment, in: NSRange(location: 0, length: words.length)) { attachment, range, _ in
            if !(attachment is MentionContinuation) { plain += (attachment as? MentionAttachment)?.shownLabel ?? words.attributedSubstring(from: range).string }
        }
        return plain
    }

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage, storage.containsAttachments(in: range) else { return super.writeSelection(to: pboard, types: types) }
        pboard.clearContents()
        return pboard.setString(Self.plain(storage.attributedSubstring(from: range)), forType: .string)
    }

    override func copy(_ sender: Any?) {
        guard selectedRange().length > 0, textStorage?.containsAttachments(in: selectedRange()) == true else { return super.copy(sender) }
        _ = writeSelection(to: .general, types: [.string])
    }

    /// The pointer is what's selecting.
    private var isPointing = false

    override func mouseDown(with event: NSEvent) {
        if pressed?(event) == true { return }
        isPointing = true
        defer { isPointing = false }
        super.mouseDown(with: event)
    }

    /// Never with an end inside a pill.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let ranges = ranges.map { NSValue(range: textStorage?.steppingOverPills($0.rangeValue, from: selectedRange(), isPointing: isPointing) ?? $0.rangeValue) }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let offered = turn.flatMap({ offer?($0, selectedRange().length > 0) }) else { return super.menu(for: event) }
        // Copy is of these words, wherever the keys are.
        offered.items.first { $0.action == #selector(NSText.copy(_:)) }?.target = self
        return offered
    }

    /// Shows words that may have grown: what's selected stays selected where the words before its end are as they were.
    private func showKeepingSelection(_ text: NSAttributedString) {
        let old = string as NSString, selected = selectedRange()
        textStorage?.setAttributedString(text)
        let end = NSMaxRange(selected), new = string as NSString
        let isSame = end <= min(old.length, new.length) && old.substring(to: end) == new.substring(to: end)
        setSelectedRange(isSame ? selected : NSRange())
    }

    override func cancelOperation(_: Any?) { leave?() }
    override func insertTab(_: Any?) { walk?(true) }
    override func insertBacktab(_: Any?) { walk?(false) }
    override func keyDown(with event: NSEvent) {
        let held = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if let turn, let act {
            // ↩ types in them: yours to be asked again, an answer's as they stand.
            switch (event.keyCode, held) {
            case (36, []), (76, []): return act(turn, turn.run == nil ? .edit : .type)
            case (36, .shift), (76, .shift): return act(turn, .continueOn)
            case (51, []), (117, []): return act(turn, .delete)
            default: break
            }
        }
        // A text that isn't typed in says no to Tab before it asks what it means.
        switch event.keyCode {
        case 48: walk?(!held.contains(.shift))
        case 53: leave?()
        case 126 where held.contains(.command): leave?()
        default: super.keyDown(with: event)
        }
    }
}

/// Fills behind code as a card does, and what types in it: as tall as its letters and no wider, where a layout manager's own fill is the whole line's.
private final class CodeGrounds: NSLayoutManager {
    private let fill: NSColor
    private var origin = CGPoint.zero

    init(_ fill: NSColor) {
        self.fill = fill
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        self.origin = origin
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }

    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange characters: NSRange, color: NSColor) {
        guard color == fill, let storage = textStorage, let drawn = NSGraphicsContext.current?.cgContext else {
            return super.fillBackgroundRectArray(rects, count: count, forCharacterRange: characters, color: color)
        }
        // To the part of a pixel, as a card's is: the layout manager's own takes in whole ones.
        drawn.saveGState()
        defer { drawn.restoreGState() }
        drawn.setShouldAntialias(true)
        let code = glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        enumerateLineFragments(forGlyphRange: code) { line, _, container, glyphs, _ in
            let part = NSIntersectionRange(glyphs, code), last = self.characterIndexForGlyph(at: NSMaxRange(part) - 1)
            guard part.length > 0, let font = storage.attribute(.font, at: last, effectiveRange: nil) as? NSFont else { return }
            var box = self.boundingRect(forGlyphRange: part, in: container)
            // The space a line is broken at reaches to the line's end.
            if (storage.string as NSString).character(at: last) == 32 {
                box.size.width = line.minX + self.location(forGlyphAt: NSMaxRange(part) - 1).x + font.advancement(forCGGlyph: self.cgGlyph(at: NSMaxRange(part) - 1)).width - box.minX
            }
            let baseline = line.minY + self.location(forGlyphAt: part.location).y
            drawn.fill(CGRect(x: box.minX + self.origin.x, y: baseline - font.ascender + self.origin.y, width: box.width, height: font.ascender - font.descender))
        }
    }
}
