import AppKit
import Palette
import Canvas
import Scheduling

/// A pull request's card while it has a time: as long as its slot, the lane's width, so it lies among the day's meetings. Its mark, title and
/// number, after a dot where it's the person's turn; where there's a second line, its times and whose turn it is; and an
/// agent's line where there's room for it under those.
@MainActor
enum SlotCard {
    static func draw(_ face: CardFace, _ slot: Slot, number: String, in frame: CGRect, _ context: RenderContext) {
        let dark = NSAppearance.currentDrawing().isDark
        CardDrawing.paper(in: frame, context)
        pieces(face, slot, number: number, size: frame.size, dark: dark)
            .draw(at: frame.origin, corners: CardStyle.cornerRadius, in: context.cg)
    }

    /// Zoomed out: its paper, a bar for its title and the line that matters most in its mark's color.
    static func drawSkeleton(_ face: CardFace, in frame: CGRect, _ context: RenderContext) {
        let inks = CardDrawing.skeletonPaper(in: frame, context), cg = context.cg, strip = face.loudest == nil ? 0 : CardStyle.gutterMiddle / 2
        let row = CGRect(x: 0, y: 0, width: frame.width, height: min(frame.height, SlotCardStyle.titleRow.height + 2 * SlotCardStyle.titleRow.minY))
        let dot = face.isYours ? CardDrawing.skeletonTurn(on: frame.size, zoom: context.zoom, middle: row.midY, after: strip) : nil
        if CardStyle.rowHeight * context.zoom >= CardStyle.skeletonLeastRow, let length = CardDrawing.columns(face.title) {
            cg.setFillColor(inks.skeletonBar)
            cg.fill(CardDrawing.bar(length, min(CardStyle.skeletonBarHeight, row.height / 2), at: CardStyle.wordsInset, in: row, of: frame, after: dot))
        }
        if let loudest = face.loudest, let color = CardStyle.skeletonHues[loudest.ink] {
            cg.setFillColor(color)
            cg.fill(CGRect(x: frame.minX, y: frame.minY, width: strip, height: frame.height))
        }
        if let dot { CardDrawing.drawTurn(dot, inks, of: frame, cg) }
        CardDrawing.ringSkeleton(inks, frame, context)
    }

    // MARK: Layout

    /// Whether a card this long has a second line.
    static func hasWords(_ height: CGFloat) -> Bool { height >= SlotCardStyle.twoLines }

    /// The turn's words, as they follow the times: "waiting on you".
    static func words(of face: CardFace) -> String? {
        guard let words = face.lines.first?.words, !words.isEmpty else { return nil }
        let first = words.prefix { $0 != " " }
        guard first.count > 1, first.first?.isUppercase == true, first.dropFirst().allSatisfy(\.isLowercase) else { return words }
        return words.prefix(1).lowercased() + words.dropFirst()
    }

    private struct Key: Hashable {
        let face: CardFace
        let times: String
        let number: String
        let size: CGSize
        let dark: Bool

        func hash(into hasher: inout Hasher) {
            hasher.combine(face.title)
            hasher.combine(times)
            hasher.combine(number)
            hasher.combine(dark)
        }
    }

    /// How many are kept; past it the lot is let go.
    private static let capacity = 512
    private static var kept: [Key: CardPieces] = [:]

    static func pieces(_ face: CardFace, _ slot: Slot, number: String, size: CGSize, dark: Bool) -> CardPieces {
        let key = Key(face: face, times: slot.times(), number: number, size: size, dark: dark)
        if let pieces = kept[key] { return pieces }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let pieces = layOut(face, slot, number: number, size: size, dark: dark)
        kept[key] = pieces
        return pieces
    }

    private static func layOut(_ face: CardFace, _ slot: Slot, number: String, size: CGSize, dark: Bool) -> CardPieces {
        var pieces = CardPieces(CardStyle.inks(dark: dark))
        let small = size.height < SlotCardStyle.oneLine, two = hasWords(size.height)
        let middle = two ? SlotCardStyle.titleRow.midY : size.height / 2
        let font = small ? SlotCardStyle.smallTitleFont : CardStyle.titleFont
        // The dot takes the mark's place, and the mark goes beside the words it's about: under it, or, with one line, after it.
        var start = CardStyle.wordsInset
        if face.isYours { pieces.turn(small ? SlotCardStyle.smallTurnSize : CardStyle.turnSize, centeredAt: CGPoint(x: CardStyle.gutterMiddle, y: middle)) }
        if let mark = face.lines.first?.mark {
            var place = CGPoint(x: CardStyle.gutterMiddle, y: middle)
            if face.isYours, two { place.y = SlotCardStyle.wordsRow.midY }
            if face.isYours, !two {
                place.x = start + CardStyle.markSize / 2
                start += SlotCardStyle.markRoom
            }
            pieces.mark(mark.symbol, pieces.inks.color(of: mark.ink), small ? SlotCardStyle.smallMarkSize : CardStyle.markSize, centeredAt: place)
        }
        var end = size.width - CardStyle.inset
        let trailingFont = small ? SlotCardStyle.smallTrailingFont : CardStyle.trailingFont
        let least = start + CardStyle.leastWords
        end = pieces.trailing(number, trailingFont, pieces.inks.quiet, endingAt: end, middle: middle, notBefore: least, as: CardWordsField.number) - CardStyle.trailingGap
        // Where there is no second line for them, its start is said before its number.
        if !two, !small {
            end = pieces.trailing(Slot.clock(slot.start, in: .autoupdatingCurrent), trailingFont, pieces.inks.quiet, endingAt: end, middle: middle, notBefore: least)
                - CardStyle.trailingGap
        }
        if let title = face.title {
            pieces.text(title, font, pieces.inks.ink, at: start, middle: middle, room: end - start, as: CardWordsField.title)
        } else {
            let height = min(CardStyle.titleBar.height, size.height / 2)
            pieces.bar(CGRect(x: start, y: middle - height / 2, width: CardStyle.titleBar.width, height: height))
        }
        guard two else { return pieces }
        let second = SlotCardStyle.wordsRow.midY, room = size.width - CardStyle.inset - CardStyle.wordsInset
        let times = slot.times(), words = words(of: face)
        let used = pieces.text(words == nil ? times : "\(times), ", CardStyle.noteFont, pieces.inks.quiet, at: CardStyle.wordsInset, middle: second, room: room)
        if let words {
            pieces.text(words, CardStyle.noteFont, pieces.inks.quiet, at: CardStyle.wordsInset + used, middle: second, room: room - used,
                        as: CardWordsField.line(0))
        }
        if let says = face.says, size.height >= SlotCardStyle.saysFits { pieces.says(says, on: size, as: CardWordsField.says) }
        return pieces
    }
}

/// A card in a slot: the fonts of the shortest, and where its lines are.
@MainActor
enum SlotCardStyle {
    /// Under this, its one line is set small: a quarter hour's.
    static let oneLine: CGFloat = 24
    /// From this on it has two lines: more than half an hour's.
    static let twoLines: CGFloat = 52
    static let titleRow = CGRect(x: 0, y: 8, width: 0, height: 24)
    static let wordsRow = CGRect(x: 0, y: 32, width: 0, height: 22)
    /// The least height an agent's line fits under the second line in.
    static let saysFits: CGFloat = 100
    static let smallTitleFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let smallTrailingFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let smallMarkSize: CGFloat = 9
    static let smallTurnSize: CGFloat = 8
    /// A mark between the dot and the title, and the gap after it.
    static let markRoom: CGFloat = 18
}
