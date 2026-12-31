import AppKit
import Canvas

/// A piece of a card on a full page: drawn as a card draws it, with a button over each thing of it that's pressed, so it's clicked, walked to
/// with Tab and read by VoiceOver.
final class PieceView: NSView {
    private var piece: CardPiece?
    private(set) var buttons: [PieceButton] = []
    private unowned let editor: CanvasEditor
    var leave: (@MainActor () -> Void)?
    var walk: (@MainActor (_ from: NSView, _ forward: Bool) -> Void)?

    override var isFlipped: Bool { true }

    init(editor: CanvasEditor) {
        self.editor = editor
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `piece` with its corner at `origin`; `said` is what VoiceOver hears of one with nothing to press. A button keeps the keys from one
    /// showing to the next while its press is there.
    func show(_ piece: CardPiece, at origin: CGPoint, said: String? = nil) {
        self.piece = piece
        frame = CGRect(origin: origin, size: piece.size)
        var kept = Dictionary(buttons.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
        buttons = piece.presses.map { press in
            let id = AnyHashable(press.id)
            let button = kept.removeValue(forKey: id) ?? PieceButton(id)
            button.frame = press.rect
            button.isOnce = press.isOnce
            button.setAccessibilityLabel(press.title)
            button.press = { [weak self] in
                guard let self else { return }
                press.press(editor)
            }
            button.leave = { [weak self] in self?.leave?() }
            button.walk = { [weak self] button, forward in self?.walk?(button, forward) }
            if button.superview !== self { addSubview(button) }
            return button
        }
        for button in subviews.compactMap({ $0 as? PieceButton }) where !buttons.contains(button) { button.removeFromSuperview() }
        setAccessibilityElement(buttons.isEmpty && said != nil)
        setAccessibilityRole(buttons.isEmpty ? .staticText : .group)
        setAccessibilityLabel(buttons.isEmpty ? said : nil)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) { piece?.draw(at: .zero) }
}

/// What's pressed of a piece: nothing of its own is drawn but the ring round it while the keys are on it.
final class PieceButton: NSButton {
    let id: AnyHashable
    var press: (@MainActor () -> Void)?
    /// A click after the first of a double click isn't one of it (`CardPress.once()`).
    var isOnce = false
    var leave: (@MainActor () -> Void)?
    var walk: (@MainActor (_ from: NSView, _ forward: Bool) -> Void)?

    init(_ id: AnyHashable) {
        self.id = id
        super.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .exterior
        target = self
        action = #selector(pressed)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func pressed() { press?() }

    override func mouseDown(with event: NSEvent) {
        if !isOnce || event.clickCount == 1 { super.mouseDown(with: event) }
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func draw(_ dirtyRect: NSRect) {}
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: PromptStyle.buttonRadius, yRadius: PromptStyle.buttonRadius).fill() }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 48: walk?(self, !event.modifierFlags.contains(.shift))
        case 53: leave?()
        case 126 where event.modifierFlags.contains(.command): leave?()
        // Held, it's one press: what it was on may have made way for a Stop.
        case 36, 76, 49: if !event.isARepeat { press?() }
        default: super.keyDown(with: event)
        }
    }
}
