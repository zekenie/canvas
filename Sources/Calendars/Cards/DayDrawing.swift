import AppKit
import Canvas
import Palette
import Scheduling

/// A day's card, drawn: its hours in miniature with what's at them, and beside those, small, what else is on its board.
@MainActor
enum DayDrawing {
    /// The smallest a day is drawn, and resized to.
    static let least = CGSize(width: 96, height: 96)
    static let inset: CGFloat = 8
    static let bar: CGFloat = 17
    static let gap: CGFloat = 2
    /// Shorter than this a block has no words; a short one is as tall as this where nothing comes right after it.
    static let leastWords: CGFloat = 11
    /// How much of the card's width the lane has when there's something beside it.
    static let laneBeside: CGFloat = 120
    static let mostMarks = 40
    /// Bars drawn of a day's all-day meetings; the last says how many more.
    static let mostBars = 3
    /// The fewest hours a small card shows, so an hour of it holds a title.
    static let leastHours = 5

    static func path(_ frame: CGRect) -> CGPath { CardSheet.path(frame, CalendarStyle.dayCorner) }

    static func draw(_ face: DayFace, in frame: CGRect, _ context: RenderContext, isSkeleton: Bool = false) {
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark, inks = DayInks(face.state, dark: dark), path = path(frame)
        if isSkeleton {
            cg.addPath(path)
            cg.setFillColor(inks.fill.cgColor)
            cg.fillPath()
        } else {
            context.fillWithShadow(path, NSColor(inks.fill))
        }
        let sheet = CardSheets.sheet([AnyHashable(face), AnyHashable(isSkeleton)], frame.size, dark: dark) { laidOut(face, frame.size, inks, words: !isSkeleton) }
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        sheet.draw(at: frame.origin, in: cg)
        cg.restoreGState()
        let width = max(face.state == .today ? CalendarStyle.todayLine : CalendarStyle.dayLine, isSkeleton ? (face.state == .today ? 2 : 1) / context.zoom : 0)
        cg.addPath(CardSheet.path(frame.insetBy(dx: width / 2, dy: width / 2), CalendarStyle.dayCorner - width / 2))
        cg.setStrokeColor(inks.line.cgColor)
        cg.setLineWidth(width)
        cg.strokePath()
    }

    /// The hours of a card: those of its row, so days side by side line up; on a card too small for that, those with something on them,
    /// `leastHours` at least.
    static func hours(of face: DayFace, isSmall: Bool) -> ClosedRange<Int> {
        let slots = face.blocks.compactMap(\.slot)
        guard isSmall, let first = slots.map({ $0.start / 60 }).min(), let last = slots.map({ min(($0.end + 59) / 60, 24) }).max() else {
            return face.row?.hours ?? DayLayout.hours(of: slots)
        }
        let short = max(0, leastHours - (last - first)), from = max(0, first - short / 2)
        return from...max(last, min(24, from + leastHours))
    }

    private static func laidOut(_ face: DayFace, _ size: CGSize, _ inks: DayInks, words: Bool) -> CardSheet {
        var sheet = CardSheet()
        let isSmall = size.height < 200, whole = size.width - 2 * inset, lane = face.marks.isEmpty ? whole : min(laneBeside, whole)
        let bars = face.blocks.filter { $0.slot == nil }, shown = min(bars.count, isSmall ? 1 : mostBars)
        for (row, block) in bars.prefix(shown).enumerated() {
            let more = bars.count - shown, isLast = more > 0 && row == shown - 1
            let rect = CGRect(x: inset, y: inset + CGFloat(row) * (bar + gap), width: whole, height: bar)
            let count = isLast ? CardSheet.width(of: "+\(more)", CalendarStyle.miniFont) + 6 : 0
            self.block(block, rect, inks, words: words, less: count, &sheet)
            if isLast, words {
                sheet.line("+\(more)", CalendarStyle.miniFont, CardInks.block(block, on: face.state, dark: inks.dark).title, at: rect.maxX - count, middle: rect.midY, room: count)
            }
        }
        // A weekday's hours begin under as many bars as any day of its row has, one at least, so an hour is at one height across the row.
        let rows = isSmall ? shown : max(min(face.row?.bars ?? shown, mostBars), 1)
        let top = inset + CGFloat(rows) * (bar + gap) + (rows > 0 ? 3 : 0), foot = size.height - inset
        let hours = hours(of: face, isSmall: isSmall), scale = (foot - top) / CGFloat(max(hours.count - 1, 1)) / 60
        func y(_ minute: CGFloat) -> CGFloat { min(max(top + (minute - CGFloat(hours.lowerBound * 60)) * scale, top), foot) }
        for block in face.blocks {
            guard let slot = block.slot else { continue }
            // One at the very end is as tall as a line all the same.
            let from = max(min(y(CGFloat(slot.start)), foot - leastWords - 1), top)
            let next = face.blocks.filter { other in
                (other.slot?.start ?? -1) >= slot.end && other.across < block.across + block.width && block.across < other.across + other.width
            }.compactMap(\.slot).map { y(CGFloat($0.start)) }.min() ?? foot
            // A short one is as tall as a line where there's room, and never runs into the next, which would look like one that begins earlier.
            let to = max(y(CGFloat(slot.end)) - gap, min(from + leastWords + 1, next - 1), from + 3)
            let start = inset + block.across * (lane + gap), width = max(block.width * (lane + gap) - gap, 4)
            self.block(block, CGRect(x: start, y: from, width: min(width, inset + lane - start), height: to - from), inks, words: words, &sheet)
        }
        if words { marks(face, CGRect(x: inset + lane + 5, y: top, width: whole - lane - 5, height: foot - top), inks, &sheet) { y((($0 - DayLayout.origin.y) / HourScale.hour) * 60) } }
        return sheet
    }

    private static func block(_ block: DayFace.Block, _ rect: CGRect, _ inks: DayInks, words: Bool, less: CGFloat = 0, _ sheet: inout CardSheet) {
        let colors = CardInks.block(block, on: inks.state, dark: inks.dark)
        // Farther out the day's own name is over them, so they're only a hint of how full it is.
        sheet.rect(rect, corner: 3, words ? colors.fill : colors.fill.over(inks.fill, alpha: 0.5))
        guard words, rect.height >= leastWords, rect.width >= 24 else { return }
        sheet.line(CardSheet.oneLine(block.title), rect.height < 13 ? CalendarStyle.shortMiniFont : CalendarStyle.miniFont, colors.title, at: rect.minX + 5, middle: rect.minY + min(rect.height, bar) / 2, room: rect.width - 8 - less)
    }

    /// What else is on the board, each where it is beside the hours, all as small as fits what's farthest across.
    private static func marks(_ face: DayFace, _ strip: CGRect, _ inks: DayInks, _ sheet: inout CardSheet, y: (CGFloat) -> CGFloat) {
        guard !face.marks.isEmpty, strip.width > 4 else { return }
        let lane = DayLayout.origin.x + HourScale.lane, far = face.marks.map(\.bounds.maxX).max() ?? 0, scale = strip.width / max(far - lane, 420)
        for mark in face.marks {
            let width = min(max(mark.bounds.width * scale, 5), strip.width), height = min(max(mark.bounds.height * scale, 5), strip.height)
            let x = min(max(strip.minX + (mark.bounds.minX - lane) * scale, strip.minX), strip.maxX - width)
            let rect = CGRect(x: x, y: min(max(y(mark.bounds.minY), strip.minY), strip.maxY - height), width: width, height: height)
            let ink = BoardGlimpse.ink(mark.tint, on: inks.fill, quiet: inks.isPast)
            if mark.isHollow {
                sheet.rect(rect, corner: 1.5, ink.over(inks.fill, alpha: 0.6))
                sheet.rect(rect.insetBy(dx: 0.75, dy: 0.75), corner: 1, ink.over(inks.fill, alpha: 0.15))
            } else {
                sheet.rect(rect, corner: 1.5, ink)
            }
        }
    }
}
