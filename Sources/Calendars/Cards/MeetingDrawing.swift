import AppKit
import Canvas
import Palette

/// A meeting's card, drawn: its calendar's color down the left and in a tint, its title and times, where it is where there's room, and a
/// small picture of its board. From a line 22 points tall to several hours, and from all of the lane to a third of it or less.
@MainActor
enum MeetingDrawing {
    /// Below this there's no room for a line of words under the title, so the title and the times are on one line. A point short of the room
    /// at the foot is let through, as `stack` lets it.
    static let leastTall = top + titleHeight + wordsHeight + clear - 1
    static let titleHeight: CGFloat = 19
    static let wordsHeight: CGFloat = 18
    static let top: CGFloat = 9
    /// Left clear under the last line.
    static let clear: CGFloat = 6
    static let gap: CGFloat = 8
    static let dotSize: CGFloat = 5
    static let dotInset: CGFloat = 4
    /// The least width with room for a picture beside the words.
    static let widthForBeside: CGFloat = 190
    /// How much of its width, or under the words its height, a picture takes: less, a step at a time, where the words need the room.
    static let shares: [CGFloat] = [1, 0.85, 0.7, 0.55]

    static func path(_ frame: CGRect) -> CGPath { CardSheet.path(frame, CalendarStyle.corner) }

    static func draw(_ face: MeetingFace, _ glimpse: BoardGlimpse?, in frame: CGRect, _ context: RenderContext) {
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark, inks = CardInks.meeting(face.color, face.tone, dark: dark)
        let sheet = sheet(face, frame.size, dark: dark)
        ground(inks, face.tone, in: frame, context)
        cg.saveGState()
        cg.addPath(path(frame))
        cg.clip()
        if let well = sheet.well?.offsetBy(dx: frame.minX, dy: frame.minY), let glimpse {
            cg.addPath(CardSheet.path(well, 5))
            cg.setFillColor(inks.well.cgColor)
            cg.fillPath()
            let inset: CGFloat = well.height < 30 ? 3 : 6
            glimpse.draw(in: well.insetBy(dx: inset, dy: inset), on: inks.well, quiet: face.tone != .ahead, in: cg)
        }
        sheet.draw(at: frame.origin, in: cg)
        if face.picture != nil, sheet.well == nil {
            cg.setFillColor(inks.words.cgColor)
            cg.fillEllipse(in: dot(in: frame))
        }
        cg.restoreGState()
    }

    /// Something is on its board, on a card with no room for the picture of it: a dot in the corner, in what is left clear of the words.
    static func dot(in frame: CGRect) -> CGRect {
        CGRect(x: frame.maxX - dotInset - dotSize, y: frame.maxY - dotInset - dotSize, width: dotSize, height: dotSize)
    }

    /// The card with nothing on it: its tint, its edge, and its calendar's color; an outline broken into dashes for one that's off.
    static func ground(_ inks: MeetingInks, _ tone: MeetingTone, in frame: CGRect, _ context: RenderContext) {
        let cg = context.cg, path = path(frame)
        if tone == .ahead {
            context.fillWithShadow(path, NSColor(inks.fill))
        } else {
            cg.addPath(path)
            cg.setFillColor(inks.fill.cgColor)
            cg.fillPath()
        }
        cg.saveGState()
        if tone != .off {
            cg.addPath(path)
            cg.clip()
            cg.setFillColor(inks.bar.cgColor)
            cg.fill(CGRect(x: frame.minX, y: frame.minY, width: CalendarStyle.bar, height: frame.height))
        } else {
            cg.setLineDash(phase: 0, lengths: [4, 3])
        }
        let half = CalendarStyle.line / 2
        cg.addPath(CardSheet.path(frame.insetBy(dx: half, dy: half), CalendarStyle.corner - half))
        cg.setStrokeColor(inks.line.cgColor)
        cg.setLineWidth(CalendarStyle.line)
        cg.strokePath()
        cg.restoreGState()
    }

    static func sheet(_ face: MeetingFace, _ size: CGSize, dark: Bool) -> CardSheet {
        CardSheets.sheet(face, size, dark: dark) { laidOut(face, size, CardInks.meeting(face.color, face.tone, dark: dark)) }
    }

    /// Where the picture goes, `shape` as tall as it is wide: at the right, as tall as it needs and the card allows; under the words of one too
    /// narrow for that, or, with no room there, small in its corner; none where there's no telling anything from it. `share`: `shares`, which
    /// one in a corner, as small as can be, doesn't go by.
    static func well(in size: CGSize, _ shape: CGFloat, share: CGFloat = 1) -> CGRect? {
        let inset: CGFloat = size.height < 40 ? 4 : 8
        if size.width >= widthForBeside {
            let width = min(124, size.width * 0.34) * (size.height < leastTall ? 0.62 : 1) * share
            return CGRect(x: size.width - inset - width, y: inset, width: width, height: min(size.height - 2 * inset, max(60, width * shape + 8), 150))
        }
        if size.height >= 126, size.width >= 70 {
            let width = size.width - CalendarStyle.inset - 6, height = min(size.height - 92, max(36, width * shape + 8), 110) * share
            return CGRect(x: CalendarStyle.inset - 2, y: size.height - 8 - height, width: width, height: height)
        }
        guard size.width >= 100, size.height >= 22 else { return nil }
        let height = min(size.height - 2 * inset, 19)
        return CGRect(x: size.width - 7 - 26, y: size.height < leastTall ? (size.height - height) / 2 : size.height - 7 - height, width: 26, height: height)
    }

    /// The words before the picture: the biggest with which the card says all it does with none, and none where any would cost some of it. A
    /// place, which can be a link of any length, has to have its line, not all of it.
    private static func laidOut(_ face: MeetingFace, _ size: CGSize, _ inks: MeetingInks) -> CardSheet {
        let bare = laidOut(face, size, inks, well: nil)
        guard let shape = face.picture else { return bare }
        var tried: CGRect?
        for share in shares {
            guard let well = well(in: size, shape, share: share), well != tried else { break }
            tried = well
            let sheet = laidOut(face, size, inks, well: well)
            // One that's whole over two lines comes out a space narrower than over one.
            let isTitled = !sheet.cut.contains("title") || (bare.cut.contains("title") && sheet.shown("title") >= bare.shown("title") - 0.5)
            let isPlaced = bare.shown("place") == 0 || sheet.shown("place") > 0
            if isTitled, isPlaced, bare.seen.allSatisfy({ sheet.seen[$0.key, default: 0] >= $0.value - 0.5 }) { return sheet }
        }
        return bare
    }

    private static func laidOut(_ face: MeetingFace, _ size: CGSize, _ inks: MeetingInks, well: CGRect?) -> CardSheet {
        var sheet = CardSheet()
        sheet.well = well
        var end = size.width - CalendarStyle.trailing, foot = size.height - clear
        // A picture in the corner takes of the lines it is beside, and nothing of the title.
        var corner: CGRect?
        if let well {
            if well.minX < size.width / 3 { foot = well.minY - 4 } else if size.width < widthForBeside, size.height >= leastTall { corner = well } else { end = well.minX - gap }
        }
        let start = size.width < 60 ? CalendarStyle.bar + 5 : CalendarStyle.inset
        let room = end - start
        if size.height < leastTall { line(face, inks, from: start, room: room, size, &sheet) } else { stack(face, inks, from: start, room: room, foot: foot, corner: corner, &sheet) }
        return sheet
    }

    /// All of it on one line: as much after the title as leaves the title whole; what became of it, where it's off, before anything.
    private static func line(_ face: MeetingFace, _ inks: MeetingInks, from start: CGFloat, room: CGFloat, _ size: CGSize, _ sheet: inout CardSheet) {
        let isShort = size.height < 30, middle = size.height / 2
        let titleFont = isShort ? CalendarStyle.shortTitleFont : CalendarStyle.titleFont, font = isShort ? CalendarStyle.shortWordsFont : CalendarStyle.wordsFont
        let title = CardSheet.width(of: face.title, titleFont)
        var tails: [[(String, RGB)]] = []
        if let off = face.off {
            tails = [[(off, inks.note)]]
        } else {
            let times = (face.times, inks.words)
            if let was = face.was { tails.append([times, (was, inks.note)]) }
            tails += [[times]] + (face.start.isEmpty ? [] : [[(face.start, inks.words)]])
        }
        func width(_ tail: [(String, RGB)]) -> CGFloat { tail.reduce(0) { $0 + CardSheet.width(of: $1.0, font) + gap } }
        var tail = tails.first { title + width($0) <= room }
        // A long title gives way to when it is, where it still says enough.
        if tail == nil { tail = tails.first { room - width($0) >= 150 } ?? tails.last { room - width($0) >= 90 } }
        let taken = tail.map(width) ?? 0
        var x = start + sheet.line(face.title, titleFont, inks.title, at: start, middle: middle, room: room - taken, as: "title") + gap
        for (words, ink) in tail ?? [] {
            x += sheet.line(words, font, ink, at: x, middle: middle + CardSheet.level(font, with: titleFont), room: start + room - x + 1) + gap
        }
    }

    /// The title, on as many lines as leave room for the times, then the times, then where it is.
    private static func stack(_ face: MeetingFace, _ inks: MeetingInks, from start: CGFloat, room: CGFloat, foot: CGFloat, corner: CGRect?, _ sheet: inout CardSheet) {
        // A word too long for the card is cut on one line, never broken over two.
        let isWhole = face.title.split(separator: " ").allSatisfy { CardSheet.width(of: String($0), CalendarStyle.titleFont) <= room }
        let most = isWhole ? max(1, min(3, Int((foot - top - wordsHeight) / titleHeight))) : 1
        var y = top + CGFloat(sheet.wrapped(face.title, CalendarStyle.titleFont, inks.title, in: CGRect(x: start, y: top, width: room, height: 0), lineHeight: titleHeight,
                                            most: most, as: "title").lines) * titleHeight
        let whole = room
        /// What the line at `y` has.
        var room: CGFloat { corner.map { y + wordsHeight > $0.minY && y < $0.maxY ? min(whole, $0.minX - 6 - start) : whole } ?? whole }
        func fits(_ text: String) -> Bool { CardSheet.width(of: text, CalendarStyle.wordsFont) <= room }
        func next(_ words: String, _ ink: RGB, as field: String? = nil) {
            guard y + wordsHeight <= foot + 1 else { return }
            sheet.line(words, CalendarStyle.wordsFont, ink, at: start, middle: y + wordsHeight / 2, room: room, as: field)
            y += wordsHeight
        }
        if let off = face.off {
            next(off, inks.note)
        } else {
            let times = fits(face.times) || face.start.isEmpty ? face.times : face.start
            if let was = face.was {
                if CardSheet.width(of: times, CalendarStyle.wordsFont) + gap + CardSheet.width(of: was, CalendarStyle.wordsFont) <= room {
                    let x = start + sheet.line(times, CalendarStyle.wordsFont, inks.words, at: start, middle: y + wordsHeight / 2, room: room) + gap
                    sheet.line(was, CalendarStyle.wordsFont, inks.note, at: x, middle: y + wordsHeight / 2, room: start + room - x + 1)
                    y += wordsHeight
                } else {
                    next(times, inks.words)
                    next(was, inks.note)
                }
            } else {
                next(times, inks.words)
            }
        }
        if let place = face.place { next(CardSheet.oneLine(place), inks.words, as: "place") }
    }

    // MARK: From afar

    /// How big the title is from afar, view points, however far.
    static let farFont = NSFont.systemFont(ofSize: 10.5, weight: .semibold)

    /// Zoomed out: its tint, its color, and its title at a size that reads, while there's room for a line of it.
    static func drawSkeleton(_ face: MeetingFace, in frame: CGRect, _ context: RenderContext) {
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark, inks = CardInks.meeting(face.color, face.tone, dark: dark), zoom = context.zoom
        cg.setFillColor(inks.fill.cgColor)
        cg.fill(frame)
        let bar = min(max(CalendarStyle.bar, 2 / zoom), frame.width)
        cg.setFillColor(inks.bar.cgColor)
        cg.fill(CGRect(x: frame.minX, y: frame.minY, width: bar, height: frame.height))
        let height = frame.height * zoom, inset = 4 / zoom, room = ((frame.width - bar - 2 * inset) * zoom / 4).rounded(.down) * 4
        guard height >= 9, room >= 20 else { return }
        let sheet = CardSheets.sheet([face.title, face.tone] as [AnyHashable] + [AnyHashable(face.color)], CGSize(width: room, height: 0), dark: dark) {
            var sheet = CardSheet()
            sheet.line(face.title, farFont, inks.title, at: 0, middle: 0, room: room)
            return sheet
        }
        sheet.draw(at: CGPoint(x: frame.minX + bar + inset, y: frame.minY + min(frame.height / 2, 11 / zoom)), scale: 1 / zoom, in: cg)
    }
}

/// The inks, worked out once a color.
@MainActor
enum CardInks {
    private struct Key: Hashable {
        let color: RGB
        let tone: MeetingTone
        let dark: Bool
    }
    private struct Block: Hashable {
        let color: RGB?
        let tone: MeetingTone
        let state: DayFace.State
        let isMeeting: Bool
        let dark: Bool
    }
    private static var meetings: [Key: MeetingInks] = [:]
    private static var blocks: [Block: (fill: RGB, title: RGB)] = [:]

    static func meeting(_ color: RGB, _ tone: MeetingTone, dark: Bool) -> MeetingInks {
        let key = Key(color: color, tone: tone, dark: dark)
        if let inks = meetings[key] { return inks }
        let inks = MeetingInks(color, tone, dark: dark)
        meetings[key] = inks
        return inks
    }

    static func block(_ block: DayFace.Block, on state: DayFace.State, dark: Bool) -> (fill: RGB, title: RGB) {
        let key = Block(color: block.color, tone: block.tone, state: state, isMeeting: block.isMeeting, dark: dark)
        if let inks = blocks[key] { return inks }
        let day = DayInks(state, dark: dark)
        let inks = block.isMeeting ? day.block(block.color ?? CalendarStyle.noColor, block.tone) : day.paper(block.color)
        blocks[key] = inks
        return inks
    }
}
