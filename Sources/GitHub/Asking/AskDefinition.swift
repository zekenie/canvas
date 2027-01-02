import AppKit
import Canvas
import Keyboard
import LanguageModels
import Mentions
import Palette
import Publishing
import SlashCommands
import TableOfContents

/// The one field everything of GitHub's is asked for in, as a card: GitHub's mark and a line of words, and under them, when there's something to say of
/// them, one line more. Its words are a link, or what somebody would call the thing. It is as wide as the cards it becomes, and stands where they will.
@MainActor
struct AskDefinition {}

@MainActor
enum AskLook {
    static let label = "GitHub"
    /// In lists, where the mark isn't.
    static let symbol = "magnifyingglass"
    static let step = "Add GitHub"
    static let command = "github"
    static let argument = "link or description"
    static let placeholder = "Link or description"
    static let settings = "Settings…"

    static let size = CGSize(width: CardStyle.width, height: 44)
    static let noteHeight: CGFloat = 34
    /// The middles of its words' line and of the note's.
    static let wordsMiddle: CGFloat = 22
    static let noteMiddle: CGFloat = 61
    static let markSide: CGFloat = 16
    static let markInk = RGB(hex: 0x1F2328)
    /// Where the sign of Return is, and where the words end, short of it.
    static let returnMiddle: CGFloat = 338
    static let returnSymbol = "return"
    static let wordsEnd: CGFloat = 327
    /// The button at the note's end.
    static let buttonHeight: CGFloat = 22
    static let buttonInset: CGFloat = 10
    static let buttonPadding: CGFloat = 9
    static let buttonCorner: CGFloat = 5
    static let buttonFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let buttonPaper = CGColor(gray: 0, alpha: 0.1)

    static let spokes = 8
    static let spinnerSide: CGFloat = 14

    /// Whether there's a line under its words, which its height goes by. Not in the file: a picture of one has none.
    static let hasNote = LayoutInputKey<Bool>("githubAskNote")

    /// Its words, drawn and typed alike: a card's, which is one paper in both appearances.
    static let text = MentionTextStyle(font: CardStyle.wordsFont, color: NSColor(CardStyle.inks(.bright, dark: false).ink), lineHeight: lineHeight)
    static let lineHeight: CGFloat = 18
    /// How much of their ink they keep while it looks for them.
    static let quietly: CGFloat = 0.62

    /// Where its words are on one in `frame`.
    static func words(in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + CardStyle.wordsInset, y: frame.minY + wordsMiddle - lineHeight / 2, width: wordsEnd - CardStyle.wordsInset, height: lineHeight + 1)
    }

    /// Where the note's button is, from the card's corner.
    static let button: CGRect = {
        let width = NSAttributedString(string: settings, attributes: [.font: buttonFont]).size().width.rounded(.up) + 2 * buttonPadding
        return CGRect(x: size.width - buttonInset - width, y: noteMiddle - buttonHeight / 2, width: width, height: buttonHeight)
    }()
}

/// Nothing stands for it: it becomes another thing.
extension AskDefinition: NeverPublic {}

extension AskDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<AskCard>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape), desk = context.service(AskDesk.self)
        let state = desk?.state(of: shape.id), isLooking = state == .looking
        let note: AskNote? = if case .said(let note)? = state { note } else { nil }
        // Left to look, it steps back as any card with nothing for you does.
        let tone: CardFace.Tone = context.isEditing || note != nil ? .bright : .dim
        let dark = NSAppearance.currentDrawing().isDark, inks = CardStyle.inks(tone, dark: dark), cg = context.cg
        CardDrawing.paper(tone, in: frame, dark: dark, context)
        let middle = CGPoint(x: frame.minX + CardStyle.gutterMiddle, y: frame.minY + AskLook.wordsMiddle)
        if isLooking {
            Self.spinner(at: middle, inks.quiet, turn: desk?.turn ?? 0, cg)
        } else {
            let side = AskLook.markSide
            GitHubMark.draw(in: CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side), (tone == .bright ? AskLook.markInk : inks.quiet).cgColor, cg)
        }
        var pieces = CardPieces(inks)
        if context.isEditing, state == nil, !shape.props.text.isBlank {
            pieces.mark(AskLook.returnSymbol, inks.quiet, CardStyle.markSize, centeredAt: CGPoint(x: AskLook.returnMiddle, y: AskLook.wordsMiddle))
        }
        if let note { Self.note(note, in: &pieces) }
        pieces.draw(at: frame.origin, corners: CardStyle.cornerRadius, in: cg)
        if note?.opensSettings == true { Self.button(at: frame.origin, inks.ink, cg) }
        guard !context.isEditing else { return }
        if shape.props.text.isBlank {
            var hint = CardPieces(inks)
            hint.text(AskLook.placeholder, CardStyle.wordsFont, inks.quiet, at: CardStyle.wordsInset, middle: AskLook.wordsMiddle, room: AskLook.wordsEnd - CardStyle.wordsInset)
            hint.draw(at: frame.origin, corners: CardStyle.cornerRadius, in: cg)
        } else {
            context.drawMentionText(Self.placement(of: shape))
        }
    }

    func indicatorPath(of shape: ShapeRecord<AskCard>, in context: ShapeContext) -> CGPath { CardDrawing.path(context.frame(of: shape)) }

    static func placement(of shape: ShapeRecord<AskCard>) -> MentionTextPlacement {
        MentionTextPlacement(shape.props.text, in: AskLook.words(in: shape.props.frame), style: AskLook.text, lines: 1)
    }

    private static func note(_ note: AskNote, in pieces: inout CardPieces) {
        pieces.bar(CGRect(x: CardStyle.inset, y: AskLook.size.height, width: AskLook.size.width - 2 * CardStyle.inset, height: 1))
        if let symbol = note.symbol {
            pieces.mark(symbol, pieces.inks.quiet, CardStyle.markSize, centeredAt: CGPoint(x: CardStyle.gutterMiddle, y: AskLook.noteMiddle))
        }
        var end = AskLook.size.width - CardStyle.inset
        if let trailing = note.trailing {
            end = pieces.trailing(trailing, CardStyle.trailingFont, pieces.inks.quiet, endingAt: end, middle: AskLook.noteMiddle) - CardStyle.trailingGap
        } else if note.opensSettings {
            end = AskLook.button.minX - CardStyle.trailingGap
        }
        pieces.text(note.words, CardStyle.wordsFont, pieces.inks.ink, at: CardStyle.wordsInset, middle: AskLook.noteMiddle, room: end - CardStyle.wordsInset)
    }

    private static func button(at corner: CGPoint, _ ink: RGB, _ cg: CGContext) {
        let rect = AskLook.button.offsetBy(dx: corner.x, dy: corner.y)
        cg.setFillColor(AskLook.buttonPaper)
        cg.addPath(CGPath(roundedRect: rect, cornerWidth: AskLook.buttonCorner, cornerHeight: AskLook.buttonCorner, transform: nil))
        cg.fillPath()
        var words = CardPieces(CardStyle.inks(.bright, dark: false))
        words.text(AskLook.settings, AskLook.buttonFont, ink, at: AskLook.button.minX + AskLook.buttonPadding, middle: AskLook.button.midY, room: .infinity)
        words.draw(at: corner, corners: 0, in: cg)
    }

    /// The system's spinner, as a card's ink draws it: eight spokes, the one it's at the darkest.
    private static func spinner(at middle: CGPoint, _ ink: RGB, turn: Int, _ cg: CGContext) {
        let unit = AskLook.spinnerSide / 16
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: middle.x, y: middle.y)
        for spoke in 0..<AskLook.spokes {
            cg.saveGState()
            cg.rotate(by: CGFloat(turn + spoke) * 2 * .pi / CGFloat(AskLook.spokes))
            let shade = 0.22 + 0.78 * CGFloat(spoke) / CGFloat(AskLook.spokes - 1)
            cg.setFillColor(ink.cgColor.copy(alpha: shade) ?? ink.cgColor)
            cg.addPath(CGPath(roundedRect: CGRect(x: -0.9 * unit, y: -7.4 * unit, width: 1.8 * unit, height: 4.2 * unit), cornerWidth: 0.9 * unit, cornerHeight: 0.9 * unit, transform: nil))
            cg.fillPath()
            cg.restoreGState()
        }
    }
}

extension AskDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<AskCard>, in context: ShapeContext) -> CGSize {
        let hasNote = context.layoutInput(AskLook.hasNote, of: shape) == true
        return CGSize(width: AskLook.size.width, height: AskLook.size.height + (hasNote ? AskLook.noteHeight : 0))
    }
}

extension AskDefinition: TakesBoundShapes {}

extension AskDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<AskCard>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape), inks = CardDrawing.skeletonPaper(.dim, in: frame, context)
        context.cg.setFillColor(inks.skeletonBar)
        context.cg.fill(CGRect(x: frame.minX + CardStyle.wordsInset, y: frame.minY + AskLook.wordsMiddle - 4, width: 180, height: 8))
        CardDrawing.ringSkeleton(inks, frame, context)
    }
}

/// Typed in as it's put down, and again by opening it. With nothing in it, it's nothing: it goes.
extension AskDefinition: Editable {
    var editsThroughStandIn: Bool { false }
    var editingStepName: String? { AskLook.step }
    func discardsWhenEditingEnds(_ props: AskCard) -> Bool { props.text.isBlank }

    func makeEditingView(for shape: ShapeRecord<AskCard>, context: EditContext<AskCard>) -> EditingView {
        let field = AskField(shape.props.text, context: context)
        context.service(AskDesk.self)?.began(context)
        context.service(AskDesk.self)?.field = field
        return EditingView(view: field, firstResponder: field.textView)
    }
}

extension PluginRegistrar {
    /// The field: its kind, the G tool, which puts one down in the middle of the view ready to type, and `/github`.
    mutating func asking(prompt: String?) {
        service { AskDesk(editor: $0, prompt: prompt) }
        shape(AskDefinition()) { ask in
            ask.label(AskLook.label, systemImage: AskLook.symbol)
            ask.tool(label: AskLook.label, systemImage: AskLook.symbol, image: GitHubMark.tool, shortcut: "g",
                     placing: ask.editingPlacement(size: AskLook.size) { AskCard() }.onlyByHand().atOnce())
            ask.mentionText { [AskDefinition.placement(of: $0)] }
            ask.contentsRow { ask, context in
                ContentsLabel(context.plainText(ask.props.text), placeholder: AskLook.label, systemImage: AskLook.symbol)
            }
            ask.accessibility { ask, editor in
                let state: String? = switch editor.service(AskDesk.self)?.state(of: ask.id) {
                case .looking: AskDesk.looking
                case .said(let note): note.words
                case nil: nil
                }
                return AccessibleTraits(value: [ask.props.text.plainText(), state ?? ""].filter { !$0.isEmpty }.joined(separator: ". "))
            }
        }
        askCommand()
    }

    /// `/github`: the field, beside what's selected; with a link or words after it, looking for them already.
    private mutating func askCommand() {
        selectionSlashCommand(.atOnce(AskLook.command, argument: AskLook.argument, step: AskLook.step, when: { _, editor in !editor.isBoardReadOnly },
                                      accepts: { _ in true }) { target, arguments, editor in
            let beside: [ShapeID] = if case .selection(let ids) = target { ids } else { [] }
            guard let placement = editor.registry.placement(forTool: ToolID(placing: AskCard.kind)) else { return }
            let words = MentionText(arguments.runs.map { run in
                switch run {
                case .text(let text): .text(text)
                case .shape(let id, let part, let label): .mention(PartAddress(id, part: part), label: label)
                }
            })
            let asking = placement.mapping { record in
                var record = record
                record.modify(as: AskCard.self) { $0.props.text = words }
                return record
            }
            guard let id = editor.insert(asking, named: AskLook.step, beside: beside), !words.isBlank else { return }
            // The command's step is over by then: what it finds goes into the field's.
            _ = editor.scheduler.schedule(after: .zero) { [weak editor] in editor?.service(AskDesk.self)?.ask(id) }
        }.makingNew().otherWords(["pr", "stack", "repo", "issue", "search"]).naming(everything: { $0.accessibleBoardName ?? "" }))
    }
}
