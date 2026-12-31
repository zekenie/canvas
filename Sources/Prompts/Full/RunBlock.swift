import AppKit
import Canvas

/// One stretch of a prompt's page (a turn, a side's name, a file, what's sent) laid out by itself from its own corner, and kept while what it's
/// of is as it was: a word that comes or a letter typed lays one out again and only moves those under it, however long the thread.
final class RunBlock: NSView {
    /// One view of what's read, the same from one laying out to the next, so what's selected in it and the keys on it stay.
    enum Role: Hashable { case words, editor, row(Int, Int), name(Int), answer(Int), typed(Int), status(Int), change(Int), blank(String), title }

    private var source: Any?
    private var views: [Role: NSView] = [:]
    private var used: Set<Role> = []
    private(set) var height: CGFloat = 0
    /// What the keys walk through in it, top to bottom, and the part each is of.
    var stops: [(view: NSView, part: RunPart)] = []
    /// Where each part of the list begins in it.
    var places: [(part: RunPart, y: CGFloat)] = []
    /// Behind what you said, and the lines across.
    var bands: [CGRect] = [], rules: [CGRect] = []
    /// Answers as their card draws them, under their words.
    var sheets: [(origin: CGPoint, sheet: PageSheet)] = []
    /// What's ringed while the keys are on the words of a turn: its band, or its answer.
    var rings: [ObjectIdentifier: CGRect] = [:]

    override var isFlipped: Bool { true }

    /// Lays it out with `make` where it's of something else than it was, and says whether it did; `make` gives its height.
    func lay<Source: Equatable>(_ source: Source, _ make: (RunBlock) -> CGFloat) -> Bool {
        if self.source as? Source == source { return false }
        self.source = source
        (used, stops, places, bands, rules, sheets, rings) = ([], [], [], [], [], [], [:])
        height = make(self)
        for (role, view) in views where !used.contains(role) {
            view.removeFromSuperview()
            views[role] = nil
        }
        needsDisplay = true
        return true
    }

    /// Laid out again at the next asking, though what it's of is the same: its look changed.
    func forget() { source = nil }

    func view<V: NSView>(_ role: Role, make: () -> V) -> V {
        used.insert(role)
        if let held = views[role] as? V { return held }
        views[role]?.removeFromSuperview()
        let made = make()
        views[role] = made
        addSubview(made)
        return made
    }

    var texts: [ReadText] { views.values.compactMap { $0 as? ReadText } }

    override func draw(_ dirtyRect: NSRect) {
        ThreadStyle.band.setFill()
        for band in bands where band.intersects(dirtyRect) { band.fill(using: .sourceOver) }
        PromptStyle.border.setFill()
        for rule in rules where rule.intersects(dirtyRect) { rule.fill(using: .sourceOver) }
        if let cg = NSGraphicsContext.current?.cgContext {
            // Its words are in the text views over it.
            for (origin, sheet) in sheets { sheet.draw(at: origin, in: cg, clip: cg.boundingBoxOfClipPath, leaving: { _ in true }) }
        }
        if let words = window?.firstResponder as? ReadText, words.superview === self, let ring = rings[ObjectIdentifier(words)] {
            let path = NSBezierPath(roundedRect: ring.insetBy(dx: 1, dy: 1), xRadius: PromptStyle.buttonRadius, yRadius: PromptStyle.buttonRadius)
            NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
            path.fill()
            NSColor.keyboardFocusIndicatorColor.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }
}
