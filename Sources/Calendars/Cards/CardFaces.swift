import Adornments
import AppKit
import Canvas
import Find
import Foundation
import Observation
import Palette
import Scheduling
import Selection
import TableOfContents

/// What a meeting's card says.
struct MeetingFace: Hashable {
    var title: String
    var tone: MeetingTone
    var color: RGB
    /// `2:00 – 3:00`, or `All day`.
    var times: String
    /// `2:00`, where there's no room for both.
    var start: String
    /// `was 2:00`, `was Tue 2:00`.
    var was: String?
    /// `Cancelled`, `Moved to Mon 4 Jan`.
    var off: String?
    var place: String?
    /// How tall the picture of its board is for how wide; nil for one that holds nothing.
    var picture: CGFloat?
}

/// What a day's card says.
struct DayFace: Hashable {
    enum State: Hashable { case past, today, ahead }

    /// Something at an hour of it: a meeting, or what the person planned.
    struct Block: Hashable {
        var title: String
        /// Its calendar's; the shape's own for something planned, if it has one.
        var color: RGB?
        var isMeeting: Bool
        var tone: MeetingTone
        /// Nil for all of the day.
        var slot: Slot?
        /// How far across the day's lane it is, and how wide, 1 being all of it.
        var across: CGFloat = 0
        var width: CGFloat = 1
    }

    /// Something else on its board: where it is, in the board's own units.
    struct Mark: Hashable {
        var bounds: CGRect
        var tint: NSColor?
        var isHollow: Bool
    }

    /// What the weekdays of a row, or days drawn level with one another, have the same, so an hour is at one height across them.
    struct Row: Hashable {
        var hours: ClosedRange<Int>
        /// The most all-day meetings any of them has.
        var bars: Int
    }

    var state: State
    var blocks: [Block]
    var marks: [Mark]
    /// Nil for a day of the weekend of a calendar's file, whose card is its own, and for a day drawn with no other beside it.
    var row: Row?
}

/// What the details on a meeting's own board say.
struct DetailsFace: Hashable {
    var title: String
    var tone: MeetingTone
    var color: RGB
    var when: String
    var was: String?
    var off: String?
    var calendar: String
    var place: String?
    var notes: String?
    var people: [EventPerson]
}

/// Per editor: what each of the kit's cards says now, kept until what it's worked out from changes, so a frame works nothing out; and tells the
/// rest of the window when what the calendar has did.
@MainActor
final class CalendarCards {
    private struct Kept<Face> {
        var record: AnyShapeRecord
        var minute: Int
        var event: CalendarEvent?
        var revision: Int
        var tints: Int
        var face: Face
    }

    private weak var editor: CanvasEditor?
    private let facts: CalendarFacts
    private var meetings: [ShapeID: Kept<MeetingFace>] = [:]
    private var days: [ShapeID: Kept<DayFace>] = [:]
    private var glimpses: [BoardID: (revision: Int, tints: Int, glimpse: BoardGlimpse)] = [:]
    private var tints = 0
    private var onCalendar: (board: BoardID, revision: Int, blocks: Set<ShapeID>)?
    /// The days drawn in the file (`CalendarBoard.drawnDays`) that are level with others, by where they are, and the hours each level shows,
    /// worked out as one of it is drawn: as of `revision`, the editor's.
    private var levels: (revision: Int, tints: Int, minute: Int, days: [Level: [ShapeRecord<DayCard>]], rows: [Level: DayFace.Row])?

    /// Days drawn on one board with their tops and their feet in two lines, whichever frames they're in.
    private struct Level: Hashable {
        var board: BoardID
        var top: CGFloat
        var height: CGFloat
    }
    private var seen: (revision: Int, today: CivilDay)?
    private var turn: ScheduledTask?

    init(editor: CanvasEditor, facts: CalendarFacts) {
        self.editor = editor
        self.facts = facts
        seen = watch()
    }

    isolated deinit { turn?.cancel() }

    // MARK: The moment

    private var board: CalendarBoard? { editor?.calendar }
    var calendar: Calendar { board?.hub.calendar ?? .autoupdatingCurrent }

    /// The day and minute it is; nil where there's no telling.
    private var moment: (day: CivilDay, minute: Int)? {
        guard let board else { return nil }
        let now = facts.now(board)
        guard now > .distantPast else { return nil }
        return (CivilDay(of: now, in: calendar), EventPiece.minute(of: now, in: calendar))
    }

    /// One number that changes each minute.
    private var stamp: Int { moment.map { $0.day.ordinal * Slot.day + $0.minute } ?? .min }

    func state(of day: CivilDay) -> DayFace.State {
        guard let today = moment?.day else { return .ahead }
        return day == today ? .today : day < today ? .past : .ahead
    }

    private func isOver(_ when: MeetingTime?) -> Bool {
        guard let when, let moment else { return false }
        return when.day < moment.day || when.day == moment.day && when.slot.map { $0.end <= moment.minute } ?? false
    }

    private func tone(of meeting: MeetingCard) -> MeetingTone { meeting.off != nil ? .off : isOver(meeting.when) ? .over : .ahead }

    /// The blocks of the board shown that are on a calendar. Asked each frame, and looked for again only after a change to the board.
    var blocksOnCalendar: Set<ShapeID> {
        guard let editor, board?.day(of: editor.board) != nil else { return [] }
        let revision = editor.file.revision(of: editor.board)
        if let kept = onCalendar, kept.board == editor.board, kept.revision == revision { return kept.blocks }
        let blocks = Set(editor.document.shapes.lazy.filter { $0.onCalendar != nil }.map(\.id))
        onCalendar = (editor.board, revision, blocks)
        return blocks
    }

    // MARK: What the calendar says

    func event(of meeting: ShapeID) -> CalendarEvent? { board.flatMap { facts.event(meeting, $0) } }

    /// The card of the meeting a board's details are of.
    func meeting(of details: MeetingDetails) -> ShapeRecord<MeetingCard>? {
        editor?.file.record(CalendarID.meeting(made: details.made))?.typed(as: MeetingCard.self)
    }

    func meeting(_ id: ShapeID) -> ShapeRecord<MeetingCard>? { editor?.file.record(id)?.typed(as: MeetingCard.self) }
    func meetings(on day: CivilDay) -> [ShapeRecord<MeetingCard>] { board?.meetings(on: day) ?? [] }
    func go(to shape: ShapeID) { editor?.goTo([shape]) }

    /// What is planned on a day's board, by when it is, for a panel's rows.
    struct Planned: Identifiable {
        let id: ShapeID
        let name: String
        let symbol: String?
        let tint: NSColor?
        let times: String
    }
    func planned(on day: ShapeID) -> [Planned] {
        guard let editor else { return [] }
        let shapes = editor.file[BoardID(owner: day)].shapes.compactMap { record in record[SlotProperty.self].map { (record, $0) } }
        return shapes.sorted { ($0.1.start, $0.1.end) < ($1.1.start, $1.1.end) }.map { record, slot in
            let kind = editor.registry.label(of: record.kind)
            return Planned(id: record.id, name: editor.tableOfContents?.name(of: record) ?? kind.name, symbol: kind.systemImage, tint: editor.tint(of: record),
                           times: DayWords.times(slot, in: calendar))
        }
    }

    /// Has a view that reads it drawn again as what the cards say changes.
    func observe() {
        guard let board else { return }
        _ = (board.revision, board.now)
    }

    // MARK: Faces

    func face(of meeting: ShapeRecord<MeetingCard>) -> MeetingFace {
        let record = AnyShapeRecord(meeting), event = event(of: meeting.id), own = BoardID(owner: meeting.id)
        let minute = stamp, revision = editor?.file.revision(of: own) ?? 0
        if let kept = meetings[meeting.id], kept.minute == minute, kept.revision == revision, kept.event == event, kept.record == record { return kept.face }
        let card = meeting.props
        let face = MeetingFace(title: Self.title(card), tone: tone(of: card), color: Self.color(card), times: card.when.map { DayWords.times($0, in: calendar) } ?? "",
                               start: card.when?.slot.map { DayWords.clock($0.start, in: calendar) } ?? "", was: was(card), off: off(card),
                               place: Self.said(event?.place), picture: glimpse(of: own).flatMap(\.shape))
        meetings[meeting.id] = Kept(record: record, minute: minute, event: event, revision: revision, tints: 0, face: face)
        return face
    }

    func face(of details: MeetingDetails) -> DetailsFace {
        guard let meeting = meeting(of: details) else {
            return DetailsFace(title: CalendarStyle.untitled, tone: .off, color: CalendarStyle.noColor, when: "", calendar: "", people: [])
        }
        let card = meeting.props, event = event(of: meeting.id)
        return DetailsFace(title: Self.title(card), tone: tone(of: card), color: Self.color(card), when: card.when.map { DayWords.when($0, in: calendar) } ?? "",
                           was: was(card), off: off(card), calendar: card.calendar, place: Self.said(event?.place), notes: Self.said(event?.notes),
                           people: event.map { Self.inOrder($0.people) } ?? [])
    }

    func face(of day: ShapeRecord<DayCard>) -> DayFace {
        var face = contents(of: day)
        // One the calendar doesn't keep is no day of the file's rows: its hours are those of the days drawn beside it.
        face.row = day.props.day.flatMap { day.id == CalendarID.day($0) ? row(of: $0) : row(drawnWith: day) }
        return face
    }

    private func row(drawnWith day: ShapeRecord<DayCard>) -> DayFace.Row? {
        guard let editor, let board, let home = editor.file.board(containing: day.id) else { return nil }
        let minute = stamp
        if levels.map({ ($0.revision, $0.tints, $0.minute) != (editor.revision, tints, minute) }) ?? true {
            var days: [Level: [ShapeRecord<DayCard>]] = [:]
            for id in board.drawnDays.keys {
                guard let home = editor.file.board(containing: id), let other = editor.file[home][id]?.typed(as: DayCard.self) else { continue }
                days[Level(board: home, top: other.frame.minY, height: other.frame.height), default: []].append(other)
            }
            levels = (editor.revision, tints, minute, days.filter { $0.value.count > 1 }, [:])
        }
        let level = Level(board: home, top: day.frame.minY, height: day.frame.height)
        if let row = levels?.rows[level] { return row }
        guard let days = levels?.days[level] else { return nil }
        let row = DayFace.Row(hours: DayLayout.hours(of: days.flatMap { contents(of: $0).blocks.compactMap(\.slot) }), bars: 0)
        levels?.rows[level] = row
        return row
    }

    /// Put together from what's on each day of the week, which is kept, so only a day something changed on is worked out again; and a card is
    /// laid out again only where this comes out another.
    private func row(of day: CivilDay) -> DayFace.Row? {
        guard !day.isWeekend else { return nil }
        let blocks = (0..<5).compactMap { editor?.file.record(CalendarID.day(day.monday + $0))?.typed(as: DayCard.self) }.map { contents(of: $0).blocks }
        return DayFace.Row(hours: DayLayout.hours(of: blocks.joined().compactMap(\.slot)), bars: blocks.map { $0.count { $0.slot == nil } }.max() ?? 0)
    }

    /// A day's face by its own board alone.
    private func contents(of day: ShapeRecord<DayCard>) -> DayFace {
        let record = AnyShapeRecord(day), own = BoardID(owner: day.id), minute = stamp, revision = editor?.file.revision(of: own) ?? 0
        if let kept = days[day.id], kept.minute == minute, kept.revision == revision, kept.tints == tints, kept.record == record { return kept.face }
        let face = workedOut(day.props.day, own)
        days[day.id] = Kept(record: record, minute: minute, event: nil, revision: revision, tints: tints, face: face)
        return face
    }

    private func workedOut(_ day: CivilDay?, _ own: BoardID) -> DayFace {
        var face = DayFace(state: day.map(state(of:)) ?? .ahead, blocks: [], marks: [])
        guard let editor, let reading = editor.reading(of: own, seen: false) else { return face }
        var others: [AnyShapeRecord] = [], meetings: [DayFace.Block] = [], planned: [DayFace.Block] = []
        for record in reading.paintOrder() {
            if let meeting = record.typed(as: MeetingCard.self) {
                guard let when = meeting.props.when else { continue }
                meetings.append(DayFace.Block(title: Self.title(meeting.props), color: Self.color(meeting.props), isMeeting: true, tone: tone(of: meeting.props), slot: when.slot))
            } else if let slot = record[SlotProperty.self] {
                let name = editor.tableOfContents?.name(of: record) ?? editor.registry.label(of: record.kind).name
                let isOver = face.state == .today && moment.map { slot.end <= $0.minute } ?? false
                planned.append(DayFace.Block(title: name, color: record.onCalendar.flatMap { RGB(hexString: $0.color) } ?? editor.tint(of: record).flatMap { RGB($0.cgColor) },
                                                isMeeting: false, tone: isOver ? .over : .ahead, slot: slot))
            } else {
                others.append(record)
            }
        }
        face.blocks = Self.inColumns(meetings, planned, on: day ?? CivilDay(ordinal: 0))
        // Whole days first, then by when they are.
        face.blocks.sort { ($0.slot?.start ?? -1, $0.across, $0.title) < ($1.slot?.start ?? -1, $1.across, $1.title) }
        face.marks = BoardGlimpse(others, in: reading, editor: editor).marks.filter { !$0.isLine }.prefix(DayDrawing.mostMarks)
            .map { DayFace.Mark(bounds: $0.bounds, tint: $0.tint, isHollow: $0.isHollow) }
        return face
    }

    /// Each where it goes across the lane: those at one time side by side, as a day's board has them, what's planned right of the meetings. By
    /// their times alone, as a card's lane is too narrow to keep where each was left.
    private static func inColumns(_ meetings: [DayFace.Block], _ planned: [DayFace.Block], on day: CivilDay) -> [DayFace.Block] {
        let blocks = meetings + planned
        let frames = DayLayout.frames(of: blocks.map { MeetingTime(day: day, slot: $0.slot) }, planned: planned.count)
        return zip(blocks, frames).map { block, frame in
            var block = block
            (block.across, block.width) = ((frame.minX - DayLayout.origin.x) / HourScale.lane, frame.width / HourScale.lane)
            return block
        }
    }

    /// To VoiceOver: where a meeting is, and how much is on its board besides its details.
    func spokenValue(_ meeting: ShapeRecord<MeetingCard>) -> String? {
        let count = editor?.file[BoardID(owner: meeting.id)].shapes.count { $0.kind != MeetingDetails.kind } ?? 0
        let held = count == 0 ? nil : count == 1 ? "1 shape" : "\(count.formatted()) shapes"
        let said = [face(of: meeting).place, held].compactMap { $0 }
        return said.isEmpty ? nil : said.joined(separator: ". ")
    }

    /// What a meeting's own board holds besides its details.
    func glimpse(of own: BoardID) -> BoardGlimpse? {
        guard let editor, let owner = own.owner, editor.file.record(owner) != nil, editor.file[own].shapes.count > 0 else { return nil }
        let revision = editor.file.revision(of: own)
        if let kept = glimpses[own], kept.revision == revision, kept.tints == tints { return kept.glimpse }
        guard let reading = editor.reading(of: own, seen: false) else { return nil }
        let glimpse = BoardGlimpse(reading.paintOrder().filter { $0.kind != MeetingDetails.kind }, in: reading, editor: editor)
        glimpses[own] = (revision, tints, glimpse)
        return glimpse
    }

    // MARK: Words

    static func title(_ card: MeetingCard) -> String {
        let title = CardSheet.oneLine(card.name).trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? CalendarStyle.untitled : title
    }

    static func color(_ card: MeetingCard) -> RGB { RGB(hexString: card.calendarColor) ?? CalendarStyle.noColor }

    private static func said(_ text: String?) -> String? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    private func was(_ card: MeetingCard) -> String? {
        guard card.off == nil, let was = card.was, let when = card.when, was != when else { return nil }
        let day = was.day == when.day ? "" : "\(DayWords.day(was.day).prefix(3)) "
        guard let slot = was.slot else { return "was \(day)all day" }
        // One that begins when it did ended at another time.
        let times = was.day == when.day && slot.start == when.slot?.start ? DayWords.times(slot, in: calendar) : DayWords.clock(slot.start, in: calendar)
        return "was \(day)\(times)"
    }

    private func off(_ card: MeetingCard) -> String? {
        switch card.off {
        case .cancelled: "Cancelled"
        case .moved(let day): "Moved to \(DayWords.day(day))"
        case nil: nil
        }
    }

    /// Those who are going first, then who may be, who hasn't said and who isn't.
    static func inOrder(_ people: [EventPerson]) -> [EventPerson] {
        let ranks: [EventPerson.Answer] = [.going, .maybe, .waiting, .declined]
        return ranks.flatMap { rank in people.filter { $0.answer == rank } }
    }

    // MARK: Changes

    private func watch() -> (revision: Int, today: CivilDay)? {
        guard let board else { return nil }
        return withObservationTracking { (board.revision, board.today) } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.willChange() }
        }
    }

    private func willChange() {
        guard turn == nil, let editor else { return }
        turn = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self else { return }
            self.turn = nil
            let before = self.seen
            self.seen = self.watch()
            self.tell(from: before)
        }
    }

    /// Only what isn't drawn each frame needs telling: Find's words, and the pills, which say which day is today.
    private func tell(from before: (revision: Int, today: CivilDay)?) {
        guard let editor else { return }
        editor.setNeedsDisplay()
        guard let now = seen else { return }
        if now.today != before?.today { editor.adornmentsDidChange(for: Set(editor.document.shapes.filter { $0.kind == DayCard.kind }.map(\.id))) }
        guard now.revision != before?.revision, let find = editor.find else { return }
        var said: Set<ShapeID> = []
        for board in editor.file.everyBoard {
            for shape in editor.file[board].shapes where shape.kind == MeetingCard.kind || shape.kind == MeetingDetails.kind { said.insert(shape.id) }
        }
        find.textsDidChange(of: said)
    }
}

extension CalendarCards: EditorService {
    func shapeTintsDidChange(in editor: CanvasEditor) { tints += 1 }

    /// A card shows what's on a board that isn't the one in view.
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if !changes.boardsReached.subtracting([editor.board]).isEmpty { editor.setNeedsDisplay() }
        for board in changes.boardsRemoved { glimpses[board] = nil }
        for id in changes.removed.union(changes.elsewhere) { (meetings[id], days[id]) = (nil, nil) }
    }
}
