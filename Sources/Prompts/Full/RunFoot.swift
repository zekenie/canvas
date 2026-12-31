import AppKit
import Canvas
import TextEditing

/// The box at the foot of a prompt's page, which stays there as the thread scrolls: the words being written, a row for each of their blanks,
/// the settings, and what the button would send beside it. Each does what it does on the card.
final class RunFoot: NSView {
    private let prompt: ShapeID
    private unowned let editor: CanvasEditor
    /// The words being written, typed in.
    private(set) var typed: PromptEditor?
    private let box = NSScrollView()
    private let holder = NSView()
    private var rows: [String: PieceView] = [:]
    /// Where each line across it is: the one over it, and the one over its button.
    private var lines: [CGRect] = []
    var leave: (@MainActor () -> Void)?
    var walk: (@MainActor (_ from: NSView, _ forward: Bool) -> Void)?
    /// What the count of what's sent does here.
    var sent: (@MainActor () -> Void)?

    override var isFlipped: Bool { true }

    init(_ prompt: ShapeID, surface: any PromptSurface, editor: CanvasEditor) {
        self.prompt = prompt
        self.editor = editor
        super.init(frame: .zero)
        guard let record = surface.shape else { return }
        let typed = PromptEditor(prompt: record, surface: surface)
        typed.textView.textContainer?.widthTracksTextView = true
        box.documentView = typed
        box.drawsBackground = false
        box.hasVerticalScroller = true
        box.autohidesScrollers = true
        addSubview(box)
        self.typed = typed
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// What the keys walk through, in order.
    var stops: [NSView] {
        (typed.map { [$0.textView as NSView] } ?? []) + rows.values.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }.flatMap(\.buttons)
    }

    /// Lays it out `width` across, its words and rows from `x`, `inner` wide; how tall it is.
    func lay(width: CGFloat, x: CGFloat, inner: CGFloat, card: PromptCard, isReadOnly: Bool) -> CGFloat {
        guard let state = editor.service(PromptState.self), let front = state.front(of: prompt) else { return 0 }
        let isAsked = !card.turns.isEmpty, settings = PromptSettings(card, catalog: state.catalog), pad = PromptStyle.padding
        var y = FullStyle.boxTop, shown: Set<String> = []
        lines = [CGRect(x: 0, y: 0, width: width, height: 1)]
        func put(_ key: String, _ piece: CardPiece, at origin: CGPoint) {
            let view = rows[key] ?? PieceView(editor: editor)
            view.leave = { [weak self] in self?.leave?() }
            view.walk = { [weak self] view, forward in self?.walk?(view, forward) }
            if view.superview == nil { addSubview(view) }
            rows[key] = view
            view.show(piece, at: origin)
            shown.insert(key)
        }
        /// A press on a setting or a row, whose menu or list hangs from where it is.
        func press(_ row: PromptRow, _ words: String, in key: String) -> CardPress {
            CardPress(row.press, "\(row.label): \(words)") { [weak self, prompt] editor in editor.promptPicks?.pick(row, of: prompt, from: self?.rows[key]) }
        }
        if let typed {
            typed.textView.isEditable = !isReadOnly
            typed.asked(isAsked)
            let height = typed.place(at: CGPoint(x: PromptStyle.nameRoom, y: 0), width: inner)
            box.frame = CGRect(x: x, y: y, width: inner, height: min(height, FullStyle.boxMost)).insetBy(dx: -PromptStyle.nameRoom, dy: 0)
            y = box.frame.maxY + FullStyle.boxGap
        }
        let needed = state.needed(of: prompt)
        for name in card.names {
            let row = PromptRow.blank(name)
            let said = PromptFront.says(row, front, settings, needed: needed, room: inner - PromptFront.width(of: name, in: PromptStyle.mono) - PromptStyle.pieceGap)
            put("blank:" + name, CardPiece.row(name, said.value, width: inner + pad * 2, look: said.isEmpty && needed.contains(row) ? .needed : .plain)
                .pressed(press(row, PromptFront.spoken(row, front, said: said.words), in: "blank:" + name)), at: CGPoint(x: x - pad, y: y))
            y += PromptStyle.rowHeight
        }
        let kept: [PromptRow] = [.skill, .model] + (settings.effort == nil ? [] : [.effort])
        if isAsked {
            let words = kept.map { row in
                let said = PromptFront.says(row, front, settings, needed: needed)
                return CardPiece.words(said.words, font: PromptStyle.mono, color: said.tone == .plain ? PromptStyle.quiet : said.tone.ink).pressed(press(row, said.words, in: "settings"))
            }
            put("settings", .line([words[0]], end: Array(words.dropFirst()), width: inner, height: ThreadStyle.settingsHeight, gap: PromptFront.width(of: " ", in: PromptStyle.mono)),
                at: CGPoint(x: x, y: y))
            y += ThreadStyle.settingsHeight
        } else {
            for row in kept {
                let said = PromptFront.says(row, front, settings, needed: needed)
                put(row.press, CardPiece.row(row.label, said.value, width: inner + pad * 2).pressed(press(row, said.words, in: row.press)), at: CGPoint(x: x - pad, y: y))
                y += PromptStyle.rowHeight
            }
        }
        y += ThreadStyle.footRule.over
        lines.append(CGRect(x: x, y: y, width: inner, height: 1))
        y += 1 + ThreadStyle.footRule.under
        let notice = editor.promptBoard?.notice(of: prompt)
        put("foot", PromptFront.foot(of: prompt, front, notice, isBusy: state.isBusy(prompt), width: inner) { [weak self] _ in self?.sent?() }, at: CGPoint(x: x, y: y))
        y += PromptFront.footHeight
        if let notice, !notice.isSignedOut {
            let prompt = prompt
            put("notice", .notice(notice, width: inner) { choice, editor in editor.promptBoard?.choose(choice, of: prompt) }, at: CGPoint(x: x, y: y + PromptStyle.pieceGap))
            y = rows["notice"].map(\.frame.maxY) ?? y
        }
        for (key, view) in rows where !shown.contains(key) {
            view.removeFromSuperview()
            rows[key] = nil
        }
        needsDisplay = true
        return y + FullStyle.boxBottom
    }

    override func draw(_ dirtyRect: NSRect) {
        PromptStyle.border.setFill()
        for line in lines { line.fill(using: .sourceOver) }
    }
}

extension PromptEditor {
    /// Puts the words at `origin`, `width` wide and at their own height; where they end. The view reaches past them at both ends, as far as a
    /// name's tint does.
    func place(at origin: CGPoint, width: CGFloat) -> CGFloat {
        var height = PromptStyle.lineHeight
        textView.textContainer?.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        if let layout = textView.textLayoutManager {
            layout.ensureLayout(for: layout.documentRange)
            height = max(height, ceil(layout.usageBoundsForTextContainer.maxY))
        }
        frame = CGRect(x: origin.x - PromptStyle.nameRoom, y: origin.y, width: width + PromptStyle.nameRoom * 2, height: height)
        bounds = CGRect(origin: .zero, size: frame.size)
        textView.frame = bounds
        return frame.maxY
    }
}
