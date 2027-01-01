import AppKit
import Canvas
import Scheduling

/// What a day's hours are drawn as, at a zoom, as far as `visible` (world units): which hours have a line and which a label. Public for
/// its tests.
public struct HoursFurniture: Equatable {
    public struct Line: Equatable {
        public var hour: Int
        public var y: CGFloat
        public var labelled: Bool
    }
    public var lines: [Line] = []
    /// The lines' two ends.
    var minX: CGFloat = 0
    var maxX: CGFloat = 0
    /// World units.
    var fontSize: CGFloat = 0

    /// Where the labels end.
    @MainActor var labelMaxX: CGFloat { minX + HoursStyle.overhang - HoursStyle.labelGap }

    /// `minute`: the time now, on today's board, whose own label takes the place of one too near it. Zoomed out, fewer hours; skeletons
    /// have no words.
    @MainActor
    public static func of(_ hours: Hours, visible: CGRect, zoom: CGFloat, skeleton: Bool, minute: Int? = nil) -> HoursFurniture {
        var furniture = HoursFurniture()
        let lane = hours.lane
        furniture.minX = lane.minX - HoursStyle.overhang
        furniture.maxX = lane.maxX + HoursStyle.overhang
        furniture.fontSize = max(HoursStyle.fontSize, HoursStyle.leastFont / zoom)
        let pitch = HourScale.hour * zoom
        func step(_ least: CGFloat) -> Int { [1, 2, 3, 6, 12].first { CGFloat($0) * pitch >= least } ?? 24 }
        let lineStep = step(HoursStyle.linePitch), labelStep = step(HoursStyle.labelPitch)
        let height = furniture.fontSize
        // Nothing is in view left of the labels or right of the lines.
        guard visible.maxX >= furniture.labelMaxX - 6 * height, visible.minX <= furniture.maxX else { return furniture }
        let nowY = minute.map { hours.y(ofMinute: $0) }
        for hour in hours.shown.lowerBound...hours.shown.upperBound where hour % lineStep == 0 {
            let y = hours.y(ofMinute: hour * 60)
            guard y >= visible.minY - height, y <= visible.maxY + height else { continue }
            let hidden = nowY.map { abs($0 - y) < height } ?? false
            furniture.lines.append(Line(hour: hour, y: y, labelled: !skeleton && hour % labelStep == 0 && !hidden))
        }
        return furniture
    }
}

/// The time now on today's board: nil on any other, and outside the hours drawn.
@MainActor
func nowMinute(in editor: CanvasEditor, hours: Hours) -> Int? {
    guard let calendar = editor.calendar, calendar.day(of: editor.board) == calendar.today, calendar.isFollowing || !calendar.keeps(editor.board) else { return nil }
    let minute = calendar.minute
    return (hours.shown.lowerBound * 60...hours.shown.upperBound * 60).contains(minute) ? minute : nil
}

/// `text`, its right edge at `maxX` and its middle at `y`.
@MainActor
private func draw(_ text: String, rightAt maxX: CGFloat, y: CGFloat, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) {
    let words = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: color])
    let box = words.size()
    words.draw(at: CGPoint(x: maxX - box.width, y: y - box.height / 2))
}

/// The hours of a day's board, under everything on it.
struct DayHoursOverlay: CanvasOverlay {
    var space: OverlaySpace { .floor }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard context.floor == nil, let hours = editor.dayHours, let calendar = editor.calendar else { return }
        let furniture = HoursFurniture.of(hours, visible: context.visibleRect, zoom: context.zoom, skeleton: context.drawsSkeletons,
                                          minute: nowMinute(in: editor, hours: hours))
        let width = HoursStyle.lineWidth / context.zoom
        for line in furniture.lines {
            // Each time: a label's words leave their own color behind.
            context.cg.setFillColor(HoursStyle.line.cgColor)
            context.cg.fill(CGRect(x: furniture.minX, y: line.y - width / 2, width: furniture.maxX - furniture.minX, height: width))
            guard line.labelled else { continue }
            Calendars.draw(DayWords.hour(line.hour, in: calendar.hub.calendar), rightAt: furniture.labelMaxX, y: line.y,
                           size: furniture.fontSize, color: HoursStyle.label)
        }
    }
}

/// The line of the time now, over the hours' lines and under everything on the board, so it runs through nobody's words: its dot and its time are
/// beside the card it is behind.
struct NowLineOverlay: CanvasOverlay {
    var space: OverlaySpace { .floor }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard context.floor == nil, let hours = editor.dayHours, let minute = nowMinute(in: editor, hours: hours), let calendar = editor.calendar else { return }
        let y = hours.y(ofMinute: minute), zoom = context.zoom
        let furniture = HoursFurniture.of(hours, visible: context.visibleRect, zoom: zoom, skeleton: context.drawsSkeletons, minute: minute)
        guard y >= context.visibleRect.minY - furniture.fontSize, y <= context.visibleRect.maxY + furniture.fontSize else { return }
        let width = HoursStyle.nowWidth / zoom, radius = HoursStyle.dot / zoom
        context.cg.setFillColor(HoursStyle.now.cgColor)
        context.cg.fill(CGRect(x: furniture.minX, y: y - width / 2, width: furniture.maxX - furniture.minX, height: width))
        context.cg.fillEllipse(in: CGRect(x: furniture.minX - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        guard !context.drawsSkeletons else { return }
        Calendars.draw(DayWords.clock(minute, in: calendar.hub.calendar), rightAt: furniture.labelMaxX, y: y, size: furniture.fontSize,
                       color: HoursStyle.now, weight: .semibold)
    }
}

/// What a day's board, and a file's board of days, take up with nothing on them: what a first visit and Zoom to Fit frame.
@MainActor
enum DayHoursArea {
    public static func of(_ board: BoardID, in editor: CanvasEditor) -> CGRect? {
        guard let calendar = editor.calendar else { return nil }
        if calendar.day(of: board) != nil {
            let hours = board == editor.board ? editor.dayHours : calendar.hours(on: board)
            guard let lane = hours?.lane else { return nil }
            return CGRect(x: lane.minX - HoursStyle.labelRoom, y: lane.minY - HoursStyle.areaPad,
                          width: HoursStyle.labelRoom + lane.width + HoursStyle.sideRoom, height: lane.height + 2 * HoursStyle.areaPad)
        }
        let span = calendar.span
        guard board.isRoot, !span.isOneDay else { return nil }
        let days = span.days.reduce(CGRect.null) { $0.union(WeekLayout.frame(of: $1, in: span)) }
        let room = HoursStyle.daysRoom
        return days.isNull ? nil : CGRect(x: days.minX - room.left, y: days.minY - room.top, width: days.width + room.left + room.right,
                                          height: days.height + room.top + room.bottom)
    }
}
