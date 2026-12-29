import Canvas
import CoreGraphics
import Scheduling

/// Where a day's meetings are on its board, from the times alone: in the lane at their hours (`HourScale`), side by side where they're at one
/// time, and those that take the whole day in a bar each over the first hour. The lane's left edge and midnight are the same on every
/// board, so nothing a person put beside an hour is ever beside another.
public enum DayLayout {
    /// The board's midnight, at the lane's left edge.
    public static let origin = CGPoint(x: 106, y: 0)
    /// The hours drawn on a day with nothing outside them.
    public static let usualHours = 8...18
    public static let barHeight: CGFloat = 30
    /// Between the bars, and between them and the first hour.
    static let barGap: CGFloat = 6
    static let barsClear: CGFloat = 14
    /// How short a meeting is drawn: one line of its title.
    static let leastMinutes = 20

    /// The hours drawn: the usual ones, and as far as anything there reaches.
    public static func hours(of slots: [Slot]) -> ClosedRange<Int> {
        slots.reduce(usualHours) { hours, slot in
            min(hours.lowerBound, slot.start / 60)...max(hours.upperBound, min((slot.end + 59) / 60, 24))
        }
    }

    /// Each meeting's frame, for meetings on one day in the order they're given: by when it is, then as given.
    /// `slots`: what else is on the hours, which shows the hours it's at. `planned`: how many of `times`, the last of them, are what the person
    /// planned, which goes right of every meeting at its time, as `Hours.places(of:)` has it on the day's board.
    public static func frames(of times: [MeetingTime], with slots: [Slot] = [], planned: Int = 0) -> [CGRect] {
        let shown = hours(of: times.compactMap(\.slot) + slots)
        let board = Hours(origin: origin, shown: shown)
        var frames = [CGRect](repeating: .zero, count: times.count)
        let bars = times.indices.filter { times[$0].isAllDay }
        for (row, index) in bars.enumerated() {
            let y = board.lane.minY - barsClear - barHeight - CGFloat(bars.count - 1 - row) * (barHeight + barGap)
            frames[index] = CGRect(x: origin.x, y: y, width: HourScale.lane, height: barHeight)
        }
        let timed = times.indices.filter { !times[$0].isAllDay }.sorted { a, b in
            let one = times[a].slot!, other = times[b].slot!
            return one.start != other.start ? one.start < other.start : one.end != other.end ? one.end > other.end : a < b
        }
        // A run, joined by being at one time, is as many columns as are ever at once in it, more only for what's planned beside them.
        var run: [(index: Int, slot: Slot)] = [], runEnd = 0
        func close() {
            var columns: [[Slot]] = [], column: [Int: Int] = [:]
            let isPlanned = { (index: Int) in index >= times.count - planned }
            for (index, slot) in run.filter({ !isPlanned($0.index) }) + run.filter({ isPlanned($0.index) }) {
                // One planned goes past the last column anything at its time is in, a meeting into the first that's free.
                let free = isPlanned(index) ? (columns.lastIndex { $0.contains(where: slot.overlaps) } ?? -1) + 1
                    : columns.firstIndex { !$0.contains(where: slot.overlaps) } ?? columns.count
                if free == columns.count { columns.append([slot]) } else { columns[free].append(slot) }
                column[index] = free
            }
            let count = CGFloat(columns.count), width = (HourScale.lane - (count - 1) * HourScale.gap) / max(count, 1)
            for (index, slot) in run {
                var frame = board.frame(of: slot)
                frame.origin.x += CGFloat(column[index]!) * (width + HourScale.gap)
                frame.size.width = width
                frames[index] = frame
            }
            run = []
        }
        for index in timed {
            // As drawn: a short one is as tall as a line, so what comes right after it goes beside it.
            let time = times[index].slot!, slot = Slot(start: time.start, minutes: max(time.minutes, leastMinutes))
            if slot.start >= runEnd { close() }
            run.append((index, slot))
            runEnd = max(runEnd, slot.end)
        }
        close()
        return frames
    }

    /// Whether a card is where its time puts it, whatever else is on at that time: nobody has moved it.
    static func isInPlace(_ card: MeetingCard) -> Bool {
        guard let when = card.when else { return false }
        guard let slot = when.slot else { return card.frame.minX == origin.x && card.frame.size == CGSize(width: HourScale.lane, height: barHeight) }
        let place = Hours(origin: origin, shown: usualHours).frame(of: slot)
        return card.frame.minY == place.minY && card.frame.minX >= place.minX - 0.5 && card.frame.maxX <= place.maxX + 0.5
    }

    /// The board's hours, with its meetings on them, but for one off the calendar that somebody has moved.
    static func board(of meetings: [MeetingCard], slots: [Slot] = []) -> Hours {
        board(meetings: meetings.filter { $0.off == nil || isInPlace($0) }.compactMap { card in card.when.map { ($0, card.frame) } }, slots: slots)
    }

    /// The board's hours, with what's on them.
    public static func board(meetings: [(time: MeetingTime, frame: CGRect)], slots: [Slot] = []) -> Hours {
        let timed = meetings.compactMap { meeting in meeting.time.slot.map { Hours.Taken(slot: $0, maxX: meeting.frame.maxX) } }
        return Hours(origin: origin, shown: hours(of: timed.map(\.slot) + slots), taken: timed)
    }
}

/// A meeting's own board: what the calendar says of it at the top left, always as big, and the rest anybody's.
public enum MeetingLayout {
    public static let details = CGRect(x: 0, y: 0, width: 380, height: 248)
}

/// Where a file of several days has its days: a row a week, Monday to Friday side by side and the weekend one over the other after them.
public enum WeekLayout {
    public static let day = CGSize(width: 176, height: 316)
    /// Between a card and the one under it, a week's or a Sunday's: the room of a day's pill, which is as big on screen however far out
    /// the view is, at the farthest a pill is drawn.
    static let pillRoom: CGFloat = 78
    static let step = CGSize(width: 192, height: day.height + pillRoom)
    /// Half of a weekday's, less the pill's room over the second.
    static let weekend = CGSize(width: day.width, height: (day.height - pillRoom) / 2)

    public static func frame(of day: CivilDay, in span: CalendarSpan) -> CGRect {
        guard let first = span.first else { return .zero }
        let row = CGFloat((day.monday - first.monday) / 7), column = CGFloat(min(day.weekday, 5))
        var frame = CGRect(x: column * step.width, y: row * step.height, width: WeekLayout.day.width, height: WeekLayout.day.height)
        guard day.isWeekend else { return frame }
        if day.weekday == 6 { frame.origin.y += frame.height - weekend.height }
        frame.size = weekend
        return frame
    }
}
