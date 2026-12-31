import AppKit
import Canvas

/// Something drawn on a card that isn't its page: a row, a button, a line of them. It knows its size, draws itself in a rectangle that big, and
/// says what of it is pressed, so a card is a column of pieces and where each is comes from one place.
@MainActor
public struct CardPiece {
    public let size: CGSize
    /// From its own corner.
    public let presses: [CardPress]
    private let drawing: @MainActor (CGRect) -> Void

    public init(size: CGSize, presses: [CardPress] = [], draw: @escaping @MainActor (CGRect) -> Void) {
        self.size = size
        self.presses = presses
        drawing = draw
    }

    /// Into the current graphics context, `y` down.
    public func draw(at corner: CGPoint) { drawing(CGRect(origin: corner, size: size)) }

    /// What's pressed, with its corner there.
    public func presses(at corner: CGPoint) -> [CardPress] { presses.map { $0.moved(by: corner) } }

    // MARK: Put together

    /// One under another.
    public static func column(_ pieces: [CardPiece], gap: CGFloat = 0) -> CardPiece {
        placed(pieces) { size, next in
            defer { size = CGSize(width: max(size.width, next.width), height: size.height + next.height + gap) }
            return CGPoint(x: 0, y: size.height)
        } trimming: { CGSize(width: $0.width, height: max(0, $0.height - gap)) }
    }

    /// Side by side, each in the middle of the line's height; `end`'s are against its far side.
    public static func line(_ pieces: [CardPiece], end: [CardPiece] = [], width: CGFloat? = nil, height: CGFloat = 0, gap: CGFloat = PromptStyle.pieceGap) -> CardPiece {
        let all = pieces + end, tallest = all.map(\.size.height).max() ?? 0, height = max(height, tallest)
        func across(_ pieces: [CardPiece]) -> CGFloat { pieces.reduce(0) { $0 + $1.size.width } + gap * CGFloat(max(0, pieces.count - 1)) }
        let natural = across(pieces) + (end.isEmpty || pieces.isEmpty ? 0 : gap) + across(end), width = width ?? natural
        var corners: [CGPoint] = [], x: CGFloat = 0
        for (index, piece) in all.enumerated() {
            if index == pieces.count { x = max(x, width - across(end)) }
            corners.append(CGPoint(x: x, y: ((height - piece.size.height) / 2).rounded()))
            x += piece.size.width + gap
        }
        return placed(all, at: corners, size: CGSize(width: width, height: height))
    }

    /// With room about it.
    public func inset(_ insets: NSEdgeInsets) -> CardPiece {
        Self.placed([self], at: [CGPoint(x: insets.left, y: insets.top)],
                    size: CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom))
    }

    /// The whole of it pressed as one.
    public func pressed(_ press: CardPress) -> CardPiece {
        var press = press
        press.rect = CGRect(origin: .zero, size: size)
        return CardPiece(size: size, presses: presses + [press], draw: drawing)
    }

    private static func placed(_ pieces: [CardPiece], place: (inout CGSize, CGSize) -> CGPoint, trimming: (CGSize) -> CGSize) -> CardPiece {
        var size = CGSize.zero
        let corners = pieces.map { place(&size, $0.size) }
        return placed(pieces, at: corners, size: trimming(size))
    }

    private static func placed(_ pieces: [CardPiece], at corners: [CGPoint], size: CGSize) -> CardPiece {
        CardPiece(size: size, presses: zip(pieces, corners).flatMap { $0.presses(at: $1) }) { rect in
            for (piece, corner) in zip(pieces, corners) { piece.draw(at: CGPoint(x: rect.minX + corner.x, y: rect.minY + corner.y)) }
        }
    }
}

// MARK: The pieces

extension CardPiece {
    /// Words, on one line cut to `width`, or on as many as they take where they `wrap`.
    public static func words(_ text: String, font: NSFont = PromptStyle.font, color: NSColor = PromptStyle.ink, width: CGFloat = .greatestFiniteMagnitude,
                      wraps: Bool = false, underlined: Bool = false) -> CardPiece {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if underlined { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        return words(NSMutableAttributedString(string: text, attributes: attributes), lineHeight: height(of: font), width: width, wraps: wraps)
    }

    private static func words(_ string: NSMutableAttributedString, lineHeight: CGFloat, width: CGFloat, wraps: Bool) -> CardPiece {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        string.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: string.length))
        let natural = wraps ? string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).size : string.size()
        let size = CGSize(width: min(width, ceil(natural.width)), height: wraps ? max(lineHeight, ceil(natural.height)) : lineHeight)
        return CardPiece(size: size) { string.draw(with: $0, options: .usesLineFragmentOrigin) }
    }

    private static func height(of font: NSFont) -> CGFloat { ceil(font.ascender - font.descender + font.leading) }

    /// A symbol of the system's, as big as the letters beside it.
    public static func symbol(_ name: String, color: NSColor = PromptStyle.quiet, size: CGFloat = PromptStyle.symbolSize) -> CardPiece {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .regular).applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return CardPiece(size: .zero) { _ in } }
        return CardPiece(size: image.size) { image.draw(in: $0, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
    }

    /// A thin line across a card, with room over and under it.
    public static func rule(width: CGFloat) -> CardPiece {
        CardPiece(size: CGSize(width: width, height: PromptStyle.ruleSpace)) { rect in
            PromptStyle.border.setFill()
            CGRect(x: rect.minX, y: rect.midY - 0.5, width: rect.width, height: 1).fill(using: .sourceOver)
        }
    }

    /// Room, and nothing in it.
    public static func space(_ height: CGFloat) -> CardPiece { CardPiece(size: CGSize(width: 0, height: height)) { _ in } }

    /// How a row of a prompt stands out.
    public enum RowLook {
        case plain
        /// What's dragged would go in it, or the keys are on it.
        case lit
        /// It's empty, and Run was asked.
        case needed
    }

    /// What a row holds, at its far side.
    public enum RowValue {
        case text(String, PromptStyle.Tone = .plain)
        case chip(String, symbol: String? = nil, ChipLook = .plain)
        /// A card's name in a chip with what's wrong with it, which is what's read where there's no room for both.
        case problem(String, said: String, symbol: String? = nil, ChipLook)
    }

    /// A row: what it's for, and what's in it, as wide as the card (`width`) and lit to its edges.
    public static func row(_ label: String, _ value: RowValue, width: CGFloat, look: RowLook = .plain) -> CardPiece {
        let inside = width - PromptStyle.padding * 2, fitted = fitted(label, value, width: width)
        let label = words(label, font: PromptStyle.mono, color: PromptStyle.quiet, width: fitted.label), room = max(0, inside - label.size.width - PromptStyle.pieceGap)
        let held = switch value {
        case .text(_, let tone): words(fitted.value, font: PromptStyle.mono, color: tone.ink, width: room)
        case .chip(_, let symbol, let look), .problem(_, _, let symbol, let look): chip(fitted.value, symbol: symbol, look, width: room)
        }
        return row([label], end: [held], width: width, look: look)
    }

    /// How wide a row's label may be, and what its value says: the label has half the row, and gives way to a warning; a name gives way to what's
    /// wrong with it.
    public static func fitted(_ label: String, _ value: RowValue, width: CGFloat) -> (label: CGFloat, value: String) {
        let inside = max(0, width - PromptStyle.padding * 2)
        let need: CGFloat = switch value {
        case .text(let text, .amber), .text(let text, .red): words(text, font: PromptStyle.mono).size.width
        case .problem(_, let said, let symbol, let look): chip(said, symbol: symbol, look).size.width
        case .text, .chip: 0
        }
        let most = max(0, min(inside / 2, inside - need - PromptStyle.pieceGap))
        guard case .problem(let name, let said, let symbol, let look) = value else {
            return switch value {
            case .text(let text, _), .chip(let text, _, _), .problem(let text, _, _, _): (most, text)
            }
        }
        let room = inside - min(most, words(label, font: PromptStyle.mono).size.width) - PromptStyle.pieceGap
        func fits(_ text: String) -> Bool { chip(text, symbol: symbol, look).size.width <= room }
        if fits("\(name) · \(said)") { return (most, "\(name) · \(said)") }
        // A letter takes a point or more, so no more of them than there are points.
        var letters = name.prefix(Int(max(0, min(room, 1_000))))
        while !letters.isEmpty, !fits("\(letters)… · \(said)") { letters.removeLast() }
        while letters.last?.isWhitespace == true { letters.removeLast() }
        return (most, letters.isEmpty ? said : "\(letters)… · \(said)")
    }

    /// A row of anything: "read SKILL.md", and 141 at its far side.
    public static func row(_ pieces: [CardPiece], end: [CardPiece] = [], width: CGFloat, look: RowLook = .plain) -> CardPiece {
        let line = line(pieces, end: end, width: width - PromptStyle.padding * 2, height: PromptStyle.rowHeight)
            .inset(NSEdgeInsets(top: 0, left: PromptStyle.padding, bottom: 0, right: PromptStyle.padding))
        return line.looking(look)
    }

    /// Lit to its edges, or ringed: a row, or one thing of several on a line.
    func looking(_ look: RowLook) -> CardPiece {
        guard look != .plain else { return self }
        return CardPiece(size: size, presses: presses) { rect in
            if look == .lit {
                PromptStyle.litFill.setFill()
                rect.fill(using: .sourceOver)
            }
            draw(at: rect.origin)
            let ring = NSBezierPath(roundedRect: rect.insetBy(dx: PromptStyle.ringWidth / 2, dy: PromptStyle.ringWidth / 2), xRadius: PromptStyle.ringRadius, yRadius: PromptStyle.ringRadius)
            ring.lineWidth = PromptStyle.ringWidth
            (look == .lit ? PromptStyle.accent : PromptStyle.amberRing).setStroke()
            ring.stroke()
        }
    }

    public enum ButtonLook {
        case plain
        /// The one that does what the card is for.
        case go
    }

    /// A small button. One that's off is drawn faint; whether it can be pressed still is whoever draws it's to say.
    public static func button(_ title: String, shortcut: String? = nil, _ look: ButtonLook = .plain, isOn: Bool = true) -> CardPiece {
        let text = words(title + (shortcut.map { " " + $0 } ?? ""), font: PromptStyle.buttonFont, color: look == .go ? PromptStyle.goInk : PromptStyle.ink)
        let size = CGSize(width: text.size.width + PromptStyle.buttonInset * 2, height: PromptStyle.buttonHeight)
        return faded(isOn ? 1 : PromptStyle.offAlpha, size) { rect in
            (look == .go ? PromptStyle.goFill : PromptStyle.buttonFill).setFill()
            NSBezierPath(roundedRect: rect, xRadius: PromptStyle.buttonRadius, yRadius: PromptStyle.buttonRadius).fill()
            text.draw(at: CGPoint(x: rect.minX + PromptStyle.buttonInset, y: rect.minY + ((size.height - text.size.height) / 2).rounded() - PromptStyle.buttonRise))
        }
    }

    public enum ChipLook {
        case plain
        /// Nothing goes to it: "not linked".
        case dashed
        /// What it stood for is gone.
        case missing
        /// A note's words, on the purple a page has them on.
        case note
        /// A count.
        case count(PromptStyle.Tone)
    }

    /// A few words in a pill, with a symbol before them.
    public static func chip(_ title: String, symbol name: String? = nil, _ look: ChipLook = .plain, width: CGFloat = .greatestFiniteMagnitude) -> CardPiece {
        let (font, ink): (NSFont, NSColor) = switch look {
        case .plain, .note: (PromptStyle.chipFont, PromptStyle.ink)
        case .dashed: (PromptStyle.chipFont, PromptStyle.quiet)
        case .missing: (PromptStyle.chipFont, PromptStyle.Tone.red.ink)
        case .count(let tone): (PromptStyle.countFont, tone.ink)
        }
        let mark = name.map { [symbol($0, color: ink, size: PromptStyle.chipSymbolSize)] } ?? [], room = width - PromptStyle.chipInset * 2
        let text = words(title, font: font, color: ink, width: max(0, room - mark.reduce(0) { $0 + $1.size.width + PromptStyle.chipGap }))
        let inside = line(mark + [text], gap: PromptStyle.chipGap), size = CGSize(width: inside.size.width + PromptStyle.chipInset * 2, height: PromptStyle.chipHeight)
        return CardPiece(size: size) { rect in
            let edge = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2 - 0.5, yRadius: rect.height / 2 - 0.5)
            switch look {
            case .note:
                PageStyle.pulledFill.setFill()
                NSBezierPath(roundedRect: rect, xRadius: PromptStyle.blankRadius, yRadius: PromptStyle.blankRadius).fill()
            case .plain, .count:
                PromptStyle.chipFill.setFill()
                NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
            case .dashed:
                edge.setLineDash([3, 2.5], count: 2, phase: 0)
                PromptStyle.quiet.setStroke()
                edge.stroke()
            case .missing:
                ink.setStroke()
                edge.stroke()
            }
            inside.draw(at: CGPoint(x: rect.minX + PromptStyle.chipInset, y: rect.minY + ((size.height - inside.size.height) / 2).rounded() - PromptStyle.chipRise))
        }
    }

    /// Words that open something when they're pressed: "about 3.3k tokens in".
    public static func link(_ title: String, tone: PromptStyle.Tone = .quiet) -> CardPiece {
        words(title, font: PromptStyle.mono, color: tone.ink, underlined: true)
    }

    /// What a card says of itself, and its choices as buttons: on one line where there's room, else the words, as many lines as they take, with the
    /// buttons under them. Each choice is pressed as `choose` says.
    public static func notice(_ notice: CardNotice, width: CGFloat, choose: @escaping @MainActor (CardNotice.Choice.ID, CanvasEditor) -> Void) -> CardPiece {
        let buttons = choices(of: notice, choose)
        let whole = line(said(notice) + buttons, height: PromptStyle.buttonHeight)
        guard let path = notice.path else { return whole.size.width > width ? stacked(notice, width: width, choose: choose) : whole }
        // The path is cut for what's beside it, down to half the card.
        let room = width - (whole.size.width > 0 ? whole.size.width + PromptStyle.pieceGap : 0)
        guard room >= width / 2 || whole.size.width == 0 else { return stacked(notice, width: width, choose: choose) }
        return line([folder(path, width: room)], end: whole.size.width > 0 ? [whole] : [], width: width, height: PromptStyle.buttonHeight)
    }

    /// A folder's path, its symbol as near it as a pill's is to its words.
    private static func folder(_ path: String, width: CGFloat) -> CardPiece {
        let mark = symbol("folder")
        return line([mark, words(path, font: PromptStyle.mono, width: width - mark.size.width - PromptStyle.chipGap)], gap: PromptStyle.chipGap)
    }

    private static func stacked(_ notice: CardNotice, quiet: NSColor = PromptStyle.quiet, width: CGFloat, choose: @escaping @MainActor (CardNotice.Choice.ID, CanvasEditor) -> Void) -> CardPiece {
        let path = notice.path.map { [folder($0, width: width)] } ?? []
        let buttons = choices(of: notice, choose)
        return column(path + said(notice, quiet: quiet, width: width, wraps: true) + (buttons.isEmpty ? [] : [flowed(buttons, width: width)]), gap: PromptStyle.pieceGap)
    }

    /// Its words and the name after them, if it has any.
    private static func said(_ notice: CardNotice, quiet: NSColor = PromptStyle.quiet, width: CGFloat = .greatestFiniteMagnitude, wraps: Bool = false) -> [CardPiece] {
        guard !notice.words.isEmpty || notice.code != nil else { return [] }
        let said = NSMutableAttributedString(string: notice.words, attributes: [.font: PromptStyle.font, .foregroundColor: notice.tone == .quiet ? quiet : PromptStyle.Tone(notice.tone).ink])
        if let code = notice.code { said.append(NSAttributedString(string: (notice.words.isEmpty ? "" : " ") + code, attributes: [.font: PromptStyle.mono, .foregroundColor: PromptStyle.ink])) }
        return [words(said, lineHeight: height(of: PromptStyle.font), width: width, wraps: wraps)]
    }

    private static func choices(of notice: CardNotice, _ choose: @escaping @MainActor (CardNotice.Choice.ID, CanvasEditor) -> Void) -> [CardPiece] {
        notice.choices.map { choice in button(choice.title).pressed(CardPress(choice.id, choice.title) { choose(choice.id, $0) }) }
    }

    /// Side by side, on as many lines as they take.
    private static func flowed(_ pieces: [CardPiece], width: CGFloat) -> CardPiece {
        var lines: [[CardPiece]] = [[]], x: CGFloat = 0
        for piece in pieces {
            if x > 0, x + piece.size.width > width {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append(piece)
            x += piece.size.width + PromptStyle.pieceGap
        }
        return column(lines.map { line($0) }, gap: PromptStyle.pieceGap)
    }

    /// What a drag will do, in a dark bubble over the board.
    public static func caption(_ said: String) -> CardPiece {
        over(words(said, font: PromptStyle.buttonFont, color: PromptStyle.bubbleInk), fill: PromptStyle.bubbleFill)
    }

    /// A question, on paper of its own, its choices under its words: outside a card (`CardNotes`), or on a skill's own ground; in a card, with
    /// an edge round it, as it's no higher than the card is.
    public static func question(_ asked: CardNotice, width: CGFloat = PromptStyle.questionWidth, isInCard: Bool = false,
                                choose: @escaping @MainActor (CardNotice.Choice.ID, CanvasEditor) -> Void) -> CardPiece {
        guard !isInCard else {
            let insets = PromptStyle.askedInsets, inside = stacked(asked, quiet: PromptStyle.ink, width: width - insets.left - insets.right, choose: choose).inset(insets)
            return CardPiece(size: CGSize(width: width, height: inside.size.height), presses: inside.presses) { rect in
                let edge = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: PageStyle.blockRadius, yRadius: PageStyle.blockRadius)
                PromptStyle.border.setStroke()
                edge.stroke()
                inside.draw(at: rect.origin)
            }
        }
        return over(stacked(asked, quiet: PromptStyle.ink, width: width - PromptStyle.bubblePadding.width * 2, choose: choose), fill: PromptStyle.floating, edge: PromptStyle.border)
    }

    private static func over(_ inside: CardPiece, fill: NSColor, edge: NSColor? = nil) -> CardPiece {
        let padding = PromptStyle.bubblePadding
        let padded = inside.inset(NSEdgeInsets(top: padding.height, left: padding.width, bottom: padding.height, right: padding.width))
        return CardPiece(size: padded.size, presses: padded.presses) { rect in
            NSGraphicsContext.saveGraphicsState()
            PromptStyle.bubbleShadow.set()
            fill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: PromptStyle.bubbleRadius, yRadius: PromptStyle.bubbleRadius).fill()
            NSGraphicsContext.restoreGraphicsState()
            if let edge {
                edge.setStroke()
                NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: PromptStyle.bubbleRadius - 0.5, yRadius: PromptStyle.bubbleRadius - 0.5).stroke()
            }
            padded.draw(at: rect.origin)
        }
    }

    private static func faded(_ alpha: CGFloat, _ size: CGSize, draw: @escaping @MainActor (CGRect) -> Void) -> CardPiece {
        guard alpha < 1 else { return CardPiece(size: size, draw: draw) }
        return CardPiece(size: size) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return }
            cg.saveGState()
            cg.setAlpha(alpha)
            // A layer as large as what's faded: with none given it's as large as what's being drawn, and a small button costs the whole frame.
            cg.beginTransparencyLayer(in: rect.insetBy(dx: -1, dy: -1), auxiliaryInfo: nil)
            draw(rect)
            cg.endTransparencyLayer()
            cg.restoreGState()
        }
    }
}
