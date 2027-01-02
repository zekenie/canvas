import AppKit
import Canvas
import Mentions
import TextEditing

/// The field: one white box with a ring round it, laid over the words it changes. In it, left to right, the name of a value being
/// given one, a quiet `=` where it is a formula, the text, and, at the right, what the formula comes to. By it, under it or over it, a
/// list or a line that says why a name can't be had.
@MainActor
final class WritingView: NSView, CardAccessibilityLabeling {
    /// The text; hidden in a field that is only a name.
    let entry = WritingText()
    /// The name of a value; nil in a field with none.
    let name: WritingText?
    private let box = WritingBox()
    private(set) var list: WritingListView?

    var look: WritingStyle.Look { didSet { if look != oldValue { dress() } } }
    /// How wide the box is, at least and at most, in view points.
    var widthRange: ClosedRange<CGFloat> = 0...WritingStyle.most { didSet { if widthRange != oldValue { needsLayout = true } } }
    /// How wide the column of names is where the value stands under others; nil for as wide as the name is.
    var nameColumn: CGFloat? { didSet { if nameColumn != oldValue { needsLayout = true } } }
    /// Whether the box is a formula's: a quiet `=` stands before the text.
    var isFormula = false { didSet { if isFormula != oldValue { needsLayout = true } } }
    /// What a formula comes to, at the right.
    var answer = "" { didSet { if answer != oldValue { needsLayout = true } } }
    /// A name is wanted and none is there.
    var needsName = false { didSet { if needsName != oldValue { dressName() } } }
    /// The text is only a name: there is no value to it.
    var isNameOnly = false { didSet { entry.isHidden = isNameOnly; dress() } }
    /// The box is drawn: a field that is only a list has none, and the list hangs under a line of words.
    var hasBox = true { didSet { box.isHidden = !hasBox; entry.isHidden = !hasBox; needsLayout = true } }
    /// The list stands over the box, not under it.
    var listIsAbove = false { didSet { if listIsAbove != oldValue { needsLayout = true } } }
    /// What VoiceOver calls the card.
    var cardAccessibilityLabel: String?

    override var isFlipped: Bool { true }

    init(look: WritingStyle.Look, hasName: Bool) {
        self.look = look
        name = hasName ? WritingText() : nil
        super.init(frame: .zero)
        clipsToBounds = false
        addSubview(box)
        if let name { addSubview(name) }
        addSubview(entry)
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func dress() {
        // The box is the same in the light and the dark, and so is what is selected in it.
        appearance = NSAppearance(named: look.isDark ? .darkAqua : .aqua)
        entry.dress(look, look.ink)
        dressName()
        needsLayout = true
    }

    private func dressName() {
        name?.dress(look, isNameOnly ? look.ink : look.quiet)
        name?.standing = NSAttributedString(string: WritingWords.name, attributes: look.attributes(needsName ? WritingStyle.needed : look.ink.withAlphaComponent(WritingStyle.offered), isItalic: true))
        name?.needsDisplay = true
    }

    // MARK: Measures

    /// Where everything stands, in a room.
    private struct Arrangement {
        var size = CGSize.zero
        var box = CGRect.zero, name = CGRect.zero, entry = CGRect.zero, list = CGRect.zero
        var lead: CGPoint?, answer: CGPoint?
    }

    private func width(of text: String) -> CGFloat { ceil(NSAttributedString(string: text, attributes: look.attributes(look.ink)).size().width) }

    /// How many lines the text takes, its pills with it.
    private func lines(in width: CGFloat) -> CGFloat {
        guard let text = entry.textStorage, text.length > 0 else { return 1 }
        let height = text
            .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]).height
        return max(1, (height / look.textLine).rounded())
    }

    private func arrange(in room: CGSize) -> Arrangement {
        var made = Arrangement()
        let pad = look.padding
        if hasBox {
            let named = name.map { max(width(of: $0.string.isEmpty ? WritingWords.name : $0.string) + 2, nameColumn ?? 0) }
            let before = isNameOnly ? 0 : (named.map { $0 + look.gap } ?? 0) + (isFormula ? look.lead : 0)
            let answered = answer.isEmpty ? 0 : width(of: answer) + look.gap
            // A pill is as wide as its name, up to all the room the text can have: the box grows to it.
            let most = max(min(widthRange.upperBound, room.width), 1)
            entry.widestPill = max(WritingStyle.leastText, most - 2 * pad.width - before - WritingStyle.caretRoom - answered)
            let text = isNameOnly ? named ?? 0 : ceil(entry.textStorage?.size().width ?? 0)
            let wanted = 2 * pad.width + before + text + WritingStyle.caretRoom + answered
            let wide = min(max(widthRange.lowerBound, min(widthRange.upperBound, wanted)), max(room.width, 1))
            let textWidth = max(WritingStyle.leastText, wide - 2 * pad.width - before - answered)
            let tall = (isNameOnly ? 1 : lines(in: textWidth)) * look.textLine
            made.box = CGRect(x: 0, y: 0, width: wide, height: tall + 2 * pad.height)
            made.name = CGRect(x: pad.width, y: pad.height, width: isNameOnly ? wide - 2 * pad.width : named ?? 0, height: look.textLine)
            made.entry = CGRect(x: pad.width + before, y: pad.height, width: textWidth, height: tall)
            if isFormula { made.lead = CGPoint(x: pad.width + before - look.lead, y: pad.height) }
            if answered > 0 { made.answer = CGPoint(x: wide - pad.width - answered + look.gap, y: pad.height) }
        } else {
            made.box.size.height = look.line
        }
        made.size = made.box.size
        guard let list else { return made }
        let wanted = list.size(in: room.width)
        made.list = CGRect(x: 0, y: made.box.height + WritingStyle.listGap, width: wanted.width, height: wanted.height)
        made.size = CGSize(width: max(made.box.width, wanted.width), height: made.list.maxY)
        if listIsAbove {
            let drop = wanted.height + WritingStyle.listGap
            made.list.origin.y = 0
            for path in [\Arrangement.box, \.name, \.entry] { made[keyPath: path].origin.y += drop }
            made.lead?.y += drop
            made.answer?.y += drop
        }
        return made
    }

    /// Its size in view points: the box, and the list by it.
    func size(in room: CGSize) -> CGSize { arrange(in: room).size }

    /// How tall the box is, which is what the board under it gives room.
    func boxHeight(in room: CGSize) -> CGFloat { arrange(in: room).box.height }

    /// How tall the list by it is, with what stands between them; 0 for none.
    func listHeight(in room: CGSize) -> CGFloat { list.map { $0.size(in: room.width).height + WritingStyle.listGap } ?? 0 }

    override func layout() {
        super.layout()
        let made = arrange(in: bounds.size)
        name?.frame = made.name
        entry.frame = made.entry
        entry.textContainer?.containerSize = CGSize(width: made.entry.width, height: .greatestFiniteMagnitude)
        list?.frame = made.list
        box.show(made.box, look: look, lead: made.lead, answer: made.answer.map { (answer, $0) })
    }

    // MARK: The list by it

    func showList(_ rows: [WritingRow], lit: Int?) -> WritingListView {
        needsLayout = true
        if let list {
            list.show(rows, lit: lit)
            return list
        }
        let made = WritingListView(rows: rows, lit: lit)
        addSubview(made)
        list = made
        return made
    }

    func hideList() {
        guard list != nil else { return }
        list?.removeFromSuperview()
        list = nil
        needsLayout = true
    }
}

/// The box of a field, with its ring and its shadow, which stand out past it, and the words nobody types: the `=`, and what the formula
/// comes to.
private final class WritingBox: NSView {
    private var box = CGRect.zero
    private var look = WritingStyle.Look.small
    private var lead: CGPoint?
    private var answer: (words: String, at: CGPoint)?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Puts it round `box`, all of it in its superview's coordinates.
    func show(_ box: CGRect, look: WritingStyle.Look, lead: CGPoint?, answer: (String, CGPoint)?) {
        (self.box, self.look, self.lead) = (box, look, lead)
        self.answer = answer.map { (words: $0.0, at: $0.1) }
        let reach = look.ring + look.shadow.width + look.shadow.height
        frame = box.insetBy(dx: -reach, dy: -reach)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let box = box.offsetBy(dx: -frame.minX, dy: -frame.minY), radius = look.radius + look.ring
        cg.saveGState()
        WritingStyle.setShadow(look.shadow, look.weight == .regular ? 0.33 : 0.47, in: cg)
        WritingStyle.ring.setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: -look.ring, dy: -look.ring), xRadius: radius, yRadius: radius).fill()
        cg.restoreGState()
        look.paper.setFill()
        NSBezierPath(roundedRect: box, xRadius: look.radius, yRadius: look.radius).fill()
        func say(_ words: String, at point: CGPoint) {
            NSAttributedString(string: words, attributes: look.attributes(look.quiet)).draw(at: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY))
        }
        if let lead { say("=", at: lead) }
        if let answer { say(answer.words, at: answer.at) }
    }
}
