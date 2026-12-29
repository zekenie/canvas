import AppKit
import Canvas
import Colors
import CoreText
import Palette
import Scheduling
import TableOfContents
import Titles
import Types

/// A subboard's card while it has a time: as long as its slot, so it lies among a day's meetings. Its symbol, its name and its times, and under them a
/// line for each thing on its board, the last saying how many more there are where they don't all fit; too short for a line, how many there are and
/// when it starts. No picture of the board, which is small enough here to say nothing, and no pill, which would lie over the slot above.
@MainActor
enum SlotCard {
    /// What a card says, and all it's drawn with.
    struct Face: Hashable {
        /// Its name; nil for one with none, which says so, dimmed.
        let name: String?
        let slot: Slot
        let lines: [ContentsLine]
        /// How many things are on its board, those the lines leave out too.
        let count: Int
        /// Its name is in the field over it.
        let isBeingNamed: Bool
    }

    // MARK: Drawing

    static func draw(_ shape: ShapeRecord<Subboard>, _ slot: Slot, in context: RenderContext) {
        let card = context.shapes.frame(of: shape), cg = context.cg, inks = Inks(context.colors(of: shape))
        let path = SubboardStyle.path(card, radius: SlotStyle.cornerRadius)
        context.fillWithShadow(path, NSColor(inks.paper))
        let face = face(of: shape, slot, height: card.height, from: context.service(ContentsState.self), isBeingNamed: context.isEditing)
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        sheet(face, card.size, inks).draw(at: card.origin, in: cg)
        if SlotLayout.hasFoot(under: face.count, in: card.height) { context.valuesFoot(of: shape, in: card)?.draw(in: cg) }
        cg.restoreGState()
        SubboardStyle.stroke(card, radius: SlotStyle.cornerRadius, inks.solid.cgColor, width: SubboardStyle.borderWidth, cg: cg)
    }

    static func face(of shape: ShapeRecord<Subboard>, _ slot: Slot, height: CGFloat, from contents: ContentsState?, isBeingNamed: Bool = false) -> Face {
        let lines = contents?.lines(of: BoardID(owner: shape.id), most: SlotLayout.room(in: height)) ?? ContentsLines([], of: 0)
        return Face(name: name(of: shape), slot: slot, lines: lines.lines, count: lines.count, isBeingNamed: isBeingNamed)
    }

    static func name(of shape: ShapeRecord<Subboard>) -> String? { TitleProperty.folded(shape[TitleProperty.self]) }

    /// Zoomed out: its paper in its border, and its name in Titles' cover over it; where that has no room, or there's no name, a bar for the name and one for
    /// each line, in its mark's color where that says something. Not both, which would run through each other.
    static func drawSkeleton(_ shape: ShapeRecord<Subboard>, in context: RenderContext) {
        let card = context.shapes.frame(of: shape), cg = context.cg, colors = context.colors(of: shape)
        SubboardStyle.skeletonCard(card, solid: colors?.solid, surface: colors?.surface, zoom: context.zoom, cg: cg)
        guard SlotStyle.rowHeight * context.zoom >= SlotStyle.skeletonLeastRow, context.service(SlotCovers.self)?.isCovered(shape.id) != true else { return }
        let inks = Inks(colors), room = card.width - SlotStyle.wordsInset - SlotStyle.inset
        func bar(_ words: String, middle: CGFloat, _ color: RGB, _ strength: CGFloat) {
            let height = min(SlotStyle.skeletonBarHeight, card.height / 2), width = min(CGFloat(words.count) * SlotStyle.skeletonColumn, room * SlotStyle.skeletonWidest)
            cg.setFillColor(color.cgColor.copy(alpha: strength) ?? color.cgColor)
            cg.fill(CGRect(x: card.minX + SlotStyle.wordsInset, y: card.minY + middle - height / 2, width: width, height: height))
        }
        if let name = name(of: shape) { bar(name, middle: SlotLayout.nameMiddle(in: card.height), inks.ink, SlotStyle.skeletonNameStrength) }
        let lines = context.service(ContentsState.self)?.lines(of: BoardID(owner: shape.id), most: SlotLayout.room(in: card.height)).lines ?? []
        for (index, line) in lines.enumerated() { bar(line.words, middle: SlotLayout.middle(ofLine: index), inks.color(of: line), SlotStyle.skeletonLineStrength) }
    }

    // MARK: What VoiceOver hears

    /// Its times, then the lines it shows, then how many more; or, with none shown, how many there are.
    static func spoken(_ slot: Slot, _ lines: ContentsLines) -> String {
        let said = lines.lines.map { [$0.words, $0.trailing, $0.spoken].compactMap { $0 }.joined(separator: ", ") }
        let rest = lines.lines.isEmpty ? SubboardStyle.caption(of: lines.count) : lines.count > said.count ? "\((lines.count - said.count).formatted()) more" : nil
        return ([slot.times()] + said + [rest].compactMap { $0 }).joined(separator: ". ")
    }

    // MARK: Layout

    private struct Key: Hashable {
        let face: Face
        let size: CGSize
        let inks: Inks
        let locale: String
    }

    /// How many are kept; past it the lot is let go.
    private static let capacity = 512
    private static var kept: [Key: SlotSheet] = [:]
    /// How many have been laid out, for the tests that say a frame lays out none.
    fileprivate(set) static var laidOut = 0

    static func sheet(_ face: Face, _ size: CGSize, _ inks: Inks) -> SlotSheet {
        let key = Key(face: face, size: size, inks: inks, locale: Locale.autoupdatingCurrent.identifier)
        if let sheet = kept[key] { return sheet }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let sheet = layOut(face, size, inks)
        kept[key] = sheet
        laidOut += 1
        return sheet
    }

    private static func layOut(_ face: Face, _ size: CGSize, _ inks: Inks) -> SlotSheet {
        var sheet = SlotSheet()
        let isShort = SlotLayout.isShort(size.height), small = size.height < SlotStyle.oneLine
        let titleFont = small ? SlotStyle.smallTitleFont : SlotStyle.titleFont, quietFont = small ? SlotStyle.smallQuietFont : SlotStyle.quietFont
        let middle = SlotLayout.nameMiddle(in: size.height), least = SlotStyle.wordsInset + SlotStyle.leastWords
        var end = size.width - SlotStyle.inset
        let quiet = isShort ? [Slot.clock(face.slot.start, in: .autoupdatingCurrent), SubboardStyle.caption(of: face.count)] : [face.slot.times()]
        for words in quiet { end = sheet.trailing(words, quietFont, inks.quiet, endingAt: end, middle: middle, notBefore: least) - SlotStyle.trailingGap }
        if !face.isBeingNamed {
            sheet.symbol(Subboard.systemImage, inks.solid, small ? SlotStyle.smallSymbolSize : SlotStyle.symbolSize, at: CGPoint(x: SlotStyle.gutterMiddle, y: middle))
            sheet.words(face.name ?? Subboard.placeholder, titleFont, face.name == nil ? inks.quiet : inks.ink, at: SlotStyle.wordsInset, middle: middle,
                        room: end - SlotStyle.wordsInset, isName: face.name != nil)
        }
        guard !isShort else { return sheet }
        if face.lines.isEmpty {
            sheet.words(SubboardStyle.caption(of: face.count), SlotStyle.rowFont, inks.quiet, at: SlotStyle.wordsInset, middle: SlotLayout.middle(ofLine: 0),
                        room: size.width - SlotStyle.inset - SlotStyle.wordsInset)
        }
        for (index, line) in face.lines.enumerated() {
            let middle = SlotLayout.middle(ofLine: index), more = face.count - face.lines.count
            let isLast = index == face.lines.count - 1
            var end = size.width - SlotStyle.inset
            if let words = isLast && more > 0 ? "+\(more.formatted()) more" : line.trailing {
                end = sheet.trailing(words, SlotStyle.quietFont, inks.quiet, endingAt: end, middle: middle, notBefore: least) - SlotStyle.trailingGap
            }
            if let symbol = line.symbol { sheet.symbol(symbol, inks.color(of: line), SlotStyle.markSize, at: CGPoint(x: SlotStyle.gutterMiddle, y: middle)) }
            sheet.words(line.words, SlotStyle.rowFont, line.isPlaceholder ? inks.quiet : inks.ink, at: SlotStyle.wordsInset, middle: middle, room: end - SlotStyle.wordsInset)
        }
        return sheet
    }

    /// What it's drawn in: the card's color, or the kind's own with none, and inks that read on its paper.
    struct Inks: Hashable {
        let paper: RGB
        let solid: RGB
        let ink: RGB
        let quiet: RGB

        @MainActor init(_ colors: SwatchColors?) {
            paper = (colors?.surface ?? SubboardStyle.cardFill.cgColor).rgb
            solid = Swatch.reading((colors?.solid ?? SubboardStyle.border.cgColor).rgb, against: [paper], atLeast: Swatch.lineContrast)
            let dark = NSAppearance.currentDrawing().isDark
            ink = Swatch.reading(dark ? SlotStyle.ink.dark : SlotStyle.ink.light, against: [paper], atLeast: Swatch.textContrast)
            quiet = Swatch.reading(dark ? SlotStyle.quiet.dark : SlotStyle.quiet.light, against: [paper], atLeast: Swatch.textContrast)
        }

        /// A line's mark: its own color, as far from it as it takes to read here; the quiet ink for one with none.
        @MainActor func color(of line: ContentsLine) -> RGB {
            line.color.map { Swatch.reading($0.cgColor.rgb, against: [paper], atLeast: Swatch.lineContrast) } ?? quiet
        }
    }
}

extension Subboard {
    /// How many cards in slots have been laid out: a frame of cards as they were lays out none.
    @MainActor public static var slotCardsLaidOut: Int { SlotCard.laidOut }
}

extension CGColor {
    fileprivate var rgb: RGB { RGB(self) ?? RGB(white: 0.5) }
}

/// Whether Titles says a card's name over it, zoomed out: asked by a render, which has no editor to ask.
@MainActor
final class SlotCovers {
    private unowned let editor: CanvasEditor
    init(editor: CanvasEditor) { self.editor = editor }
    func isCovered(_ id: ShapeID) -> Bool { editor.hasTitleCover(id) }
}

extension SlotCovers: EditorService {}

/// Where things are on a card this tall: what draws it, what types its name and what says its values agree.
@MainActor
enum SlotLayout {
    /// Too short for a line under its name.
    static func isShort(_ height: CGFloat) -> Bool { height < SlotStyle.firstRow + SlotStyle.rowHeight + SlotStyle.footInset }

    /// How many lines fit.
    static func room(in height: CGFloat) -> Int {
        isShort(height) ? 0 : Int((height - SlotStyle.firstRow - SlotStyle.footInset) / SlotStyle.rowHeight)
    }

    static func nameMiddle(in height: CGFloat) -> CGFloat { isShort(height) ? height / 2 : SlotStyle.titleMiddle }
    static func middle(ofLine index: Int) -> CGFloat { SlotStyle.firstRow + (CGFloat(index) + 0.5) * SlotStyle.rowHeight }

    /// Whether a card has room for its values under all its lines, or under "Empty": the lines come first.
    static func hasFoot(under count: Int, in height: CGFloat) -> Bool {
        !isShort(height) && height - SlotStyle.firstRow - CGFloat(max(count, 1)) * SlotStyle.rowHeight >= SlotStyle.valuesRoom
    }
}

/// The card's sizes, fonts and inks in a slot, in world units: where its words start and end, and their weights, are a pull request's and a meeting's
/// there, so the day reads as one column.
@MainActor
enum SlotStyle {
    static let cornerRadius: CGFloat = 8
    static let gutterMiddle: CGFloat = 19
    static let wordsInset: CGFloat = 35
    static let inset: CGFloat = 14
    static let trailingGap: CGFloat = 10
    /// The least its name and a line's words keep, however long what's at the end is.
    static let leastWords: CGFloat = 80
    static let titleMiddle: CGFloat = 19
    /// Where the first line's row begins, how tall each is, and what's left clear under the last.
    static let firstRow: CGFloat = 33
    static let rowHeight: CGFloat = 18
    static let footInset: CGFloat = 5
    /// Under this, its one line is set small: a quarter hour's.
    static let oneLine: CGFloat = 24
    /// What its values take along its foot, with a little over them.
    static let valuesRoom: CGFloat = 34

    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let smallTitleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let rowFont = NSFont.systemFont(ofSize: 13)
    /// Its times, and what's at a line's end.
    static let quietFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    static let smallQuietFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    static let symbolSize: CGFloat = 12
    static let smallSymbolSize: CGFloat = 8
    static let markSize: CGFloat = 10
    /// How far a ring round its name stands off its first and last letters.
    static let ringOutset: CGFloat = 5
    /// The widest a mark is drawn.
    static let widestMark: CGFloat = 14

    static let ink = Tone(light: RGB(white: 0.1), dark: RGB(white: 0.93))
    static let quiet = Tone(light: RGB(hex: 0x69696D), dark: RGB(hex: 0xA0A0A6))

    // Zoomed out.

    static let skeletonBarHeight: CGFloat = 8
    /// How long a line's bar is, a character.
    static let skeletonColumn: CGFloat = 6.5
    /// The least a row is on screen, view points, for its bar to be drawn.
    static let skeletonLeastRow: CGFloat = 3
    /// The most of the card's room a bar takes, and how strong a name's and a line's are.
    static let skeletonWidest: CGFloat = 0.8
    static let skeletonNameStrength: CGFloat = 0.6
    static let skeletonLineStrength: CGFloat = 0.35
}
