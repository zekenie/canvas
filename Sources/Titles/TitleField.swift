import Adornments
import AppKit
import Canvas
import TextEditing

// A title typed in its pill: the line a shape's name is typed in, laid over the pill above its top-left corner, as the
// pill is: its capsule and symbol (Adornments' chip, as wide as what's typed needs), and over it one line of text in
// the pill's font and ink, the caret in it; or over its tab, for a kind whose title is one, in the tab's colors and corners.
// A kind whose shapes are named as they're put down hosts it: one with more to type (the engineering kit's table: "the caret
// in its name") at the top of its editing view (LineRows', over the shape and the row above it), one with nothing else as its
// whole editing view (`NamedAsPlaced`, a frame). Each change is written as the title in the editing session's step: the step
// that placed the shape ("Add Table"), or the session's own (`editingStepName`, "Rename Table"). Return and Escape end it,
// keeping what was typed; Tab and ⇧Tab say so too, for a host with stops after it or before it.

/// The line a shape's title is typed in, over its pill: a text view with no autocorrect, quotes, dashes or lists,
/// that hands each change, and the key that ends it, to its host, read through the one key table (`KeyMeaning`). Its
/// bounds are world units, as an editing view's are, its height the pill row's; it draws the chip as wide as its text
/// needs and takes presses only there.
@MainActor
public final class TitleField: NSView, NSTextViewDelegate {
    /// How typing ended: Return, Escape, Tab or ⇧Tab. Each keeps what was typed.
    public enum Ending: Sendable { case done, escape, tab, backTab }

    public let field: EditingTextView
    /// The title as typed, after each change.
    public var typed: ((String) -> Void)?
    /// Return, Escape, Tab or ⇧Tab.
    public var finished: ((Ending) -> Void)?
    /// The field gave up the keyboard, whatever took it (a click on the canvas, editing ended, another stop).
    public var left: (() -> Void)?
    /// The field took the keyboard (a press on the chip, VoiceOver's): for a host whose keys were elsewhere, in a row under it.
    public var began: (() -> Void)?
    /// ↓, for a host with stops under the title (a table's rows): true takes it. Unset, ↓ is the text's.
    public var onDown: (() -> Bool)?
    /// What's typed can't be used, for a host that takes only some words (a link): its ring is red, until the next change.
    public var isWrong = false {
        didSet { if isWrong != oldValue { needsDisplay = true } }
    }
    /// The least its chip is, view points: for a host whose pill under it goes on saying what it did until the typing is done, which a shorter
    /// text would let show past the chip.
    public var leastWidth: CGFloat = 0 {
        didSet { if leastWidth != oldValue { needsLayout = true; needsDisplay = true } }
    }
    /// The pill as it's drawn with no text: its symbol and tint.
    private let chip: AdornmentLabel
    /// The pill as it's drawn while nothing is typed: its placeholder, dimmed, where the kind gives one.
    private let empty: AdornmentLabel?
    /// What the pill says, dimmed, while nothing is typed ("Table", "Enum"): nil for none, where the field is a caret's room.
    public let placeholder: String?
    /// Where what it's typed over stands: the row above the shape (its pill), or its top edge (its tab), whose corners it has.
    private let place: AdornmentPlacement

    /// A field holding `title`, its caret at the end, over a pill with `systemImage` first and in `tint` (nil: the
    /// pill's gray), or over a tab (`overTab`); while it holds nothing, the pill's `placeholder` shows dimmed after the caret, as
    /// the pill under it says it, so nothing moves as typing starts. `name` is what VoiceOver calls it.
    public init(title: String?, systemImage: String?, tint: AdornmentTint?, placeholder: String? = nil, overTab: Bool = false, name: String) {
        self.placeholder = placeholder
        place = overTab ? .onTopEdge : .aboveTopLeft
        let blank = AdornmentLabel(" ", systemImage: systemImage)
        chip = tint.map { blank.tinted($0) } ?? blank
        empty = placeholder.map { placeholder in
            let label = AdornmentLabel(placeholder: placeholder, systemImage: systemImage)
            return tint.map { label.tinted($0) } ?? label
        }
        field = TitleTextView()
        super.init(frame: .zero)
        let ink = chip.textInk
        field.textColor = ink
        field.insertionPointColor = ink
        field.string = title ?? ""
        field.setSelectedRange(NSRange(location: (title ?? "").utf16.count, length: 0))
        field.delegate = self
        field.setAccessibilityLabel(name)
        addSubview(field)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override var isFlipped: Bool { true }

    /// Whether its text has the keyboard: what its ring shows (a host with rows under it moves the keys to them).
    public var hasKeys: Bool { field.window?.firstResponder === field }

    /// World units a view point, as the pill is drawn: its row's height in the bounds.
    private var scale: CGFloat { max(bounds.height / AdornmentLayout.rowHeight, .leastNormalMagnitude) }

    /// How wide the chip is, view points: its text as typed (a caret's room when empty), its symbol, its padding.
    public var chipWidth: CGFloat {
        if field.string.isEmpty, let empty { return max(leastWidth, empty.contentSize.width) }
        let text = NSAttributedString(string: field.string, attributes: [.font: AdornmentLabel.rowFont]).size().width
        return max(leastWidth, (chip.textStart + max(text, TitleFieldStyle.caretRoom) + AdornmentLabel.textEnd).rounded(.up))
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeField()
    }

    public override func setBoundsSize(_ newSize: NSSize) {
        super.setBoundsSize(newSize)
        placeField()
    }

    public override func layout() {
        super.layout()
        placeField()
    }

    /// The text's line, where the pill sets its text, in the pill's font at its size in world units.
    private func placeField() {
        let scale = scale, font = NSFont(descriptor: AdornmentLabel.rowFont.fontDescriptor, size: AdornmentLabel.rowFont.pointSize * scale)
            ?? AdornmentLabel.rowFont
        if field.font != font {
            field.font = font
            field.typingAttributes = [.font: font, .foregroundColor: chip.textInk]
        }
        let line = ceil(font.ascender - font.descender + font.leading)
        let start = chip.textStart * scale
        let frame = CGRect(x: start, y: ((bounds.height - line) / 2), width: max(0, min(bounds.width, chipWidth * scale) - start),
                           height: line)
        if field.frame != frame { field.frame = frame }
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let scale = scale, width = min(chipWidth, bounds.width / scale)
        if field.string.isEmpty, let empty, empty.contentSize.width >= width {
            empty.draw(at: .zero, scale: scale, as: place, in: cg)
        } else {
            chip.drawChip(width: width, at: .zero, scale: scale, as: place, in: cg)
        }
        // The ring a field that has the keys shows, round the chip: a host that moves the keys to a row under it shows none.
        guard hasKeys || isWrong else { return }
        let reach = TitleFieldStyle.ringWidth * scale / 2
        let ring = CGRect(x: 0, y: 0, width: width * scale, height: bounds.height).insetBy(dx: -reach, dy: -reach)
        let radius = place == .onTopEdge ? AdornmentLayout.tabRadius * scale + reach : ring.height / 2
        cg.addPath(CGPath(roundedRect: ring, cornerWidth: radius, cornerHeight: radius, transform: nil))
        cg.setStrokeColor((isWrong ? TitleFieldStyle.wrongRing : TitleFieldStyle.ring).cgColor)
        cg.setLineWidth(TitleFieldStyle.ringWidth * scale)
        cg.strokePath()
    }

    /// The chip as it's drawn now, in the field's coordinates: what is kept in view as it's typed in.
    var chipRect: CGRect { CGRect(x: 0, y: 0, width: min(chipWidth * scale, bounds.width), height: bounds.height) }

    /// Presses on the chip are the field's; anywhere else in its row they go on to what's under it.
    public override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard local.x <= chipWidth * scale, bounds.contains(local) else { return nil }
        return field.hitTest(local) ?? field
    }

    public func textDidChange(_ notification: Notification) {
        isWrong = false
        needsLayout = true
        needsDisplay = true
        typed?(field.string)
    }

    public func textDidEndEditing(_ notification: Notification) { left?() }

    public func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let reading = KeyMeaning.Reading(command: selector) else { return false }
        switch reading.meaning {
        // A title is one line: Return with a modifier ends it as Return does, and types no line break.
        case .activate, .finish: finished?(.done)
        case .back: finished?(.escape)
        case .next: finished?(.tab)
        case .previous: finished?(.backTab)
        case .down: return onDown?() ?? false
        default: return false
        }
        return true
    }

    // MARK: Where it goes

    /// Where a shape's title pill is while it's typed in, in world units at `zoom`: the row above `frame`'s top edge,
    /// from its left end, as tall as the pill and `TitleFieldStyle.reach` past the shape's right edge, so a title
    /// longer than the shape has room.
    public static func pillRow(above frame: CGRect, zoom: CGFloat) -> CGRect {
        let scale = AdornmentLayout.scale(atZoom: zoom)
        return CGRect(x: frame.minX, y: frame.minY - (AdornmentLayout.rowGap + AdornmentLayout.rowHeight) * scale,
                      width: frame.width + TitleFieldStyle.reach * scale, height: AdornmentLayout.rowHeight * scale)
    }

    /// The editing frame of a shape whose title is typed in its pill, with more to type in the shape itself: its frame and the
    /// row above it.
    public static func editingFrame(around frame: CGRect, zoom: CGFloat) -> CGRect {
        frame.union(pillRow(above: frame, zoom: zoom))
    }

    /// Where a shape's title tab is while it's typed in, in world units at `zoom`: from the tab's corner where it stands now
    /// (`corner`: off its edge, slid past another; nil where the edge has no room for one), else from where one starts on
    /// `frame`'s top edge, the tab's height, `TitleFieldStyle.reach` past the shape's right edge.
    static func tabRow(at corner: CGPoint?, on frame: CGRect, zoom: CGFloat) -> CGRect {
        let unit = 1 / zoom
        let start = corner ?? CGPoint(x: frame.minX + AdornmentLayout.tabInset * unit, y: frame.minY - AdornmentLayout.tabHeight / 2 * unit)
        return CGRect(x: start.x, y: start.y, width: max(0, frame.maxX - start.x) + TitleFieldStyle.reach * unit, height: AdornmentLayout.tabHeight * unit)
    }
}

/// The text view the title is typed in: one line, nothing substituted, no undo of its own (each change is a step's), so
/// Edit ▸ Undo is the board's while it has the keyboard ("Undo Add Table").
private final class TitleTextView: EditingTextView, UndoesBoardWhenEmpty {
    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isRichText = false
        drawsBackground = false
        allowsUndo = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        commitsOnLeaving = false
        textContainerInset = .zero
        isHorizontallyResizable = true
        isVerticallyResizable = false
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = false
        textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.maximumNumberOfLines = 1
    }

    /// NSTextView's `init(frame:)` makes its text system and calls `init(frame:textContainer:)`, where it's set up.
    init() { super.init(frame: .zero) }

    // Its chip's ring is drawn while it has the keys: the chip is drawn again as they come and go.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            superview?.needsDisplay = true
            (superview as? TitleField)?.began?()
        }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { superview?.needsDisplay = true }
        return resigned
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// The title field's measures, view points.
@MainActor
enum TitleFieldStyle {
    /// What an empty field's chip keeps for the caret.
    static let caretRoom: CGFloat = 4
    /// The ring round the chip while it has the keys: the system's focus ring.
    static let ringWidth: CGFloat = 2
    static var ring: NSColor { .keyboardFocusIndicatorColor }
    static let wrongRing = NSColor.systemRed
    /// How far past the shape's right edge the row a title is typed in reaches.
    static let reach: CGFloat = 200
}
