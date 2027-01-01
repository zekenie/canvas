import Canvas
import Foundation
import Scheduling
import TableOfContents
import Titles

/// The blocks of a file's days that are on one of the person's calendars, between one reading and the next: what the calendar answered to
/// what was asked for them, till the file has it, and what is waited with. What they and their events come to is `BlockPlan`'s.
@MainActor
struct BlockBook {
    /// What came of asking, by block, till it's written in the file: what is remembered of its event now, nil for none.
    var settled: [ShapeID: BlockLink?] = [:]
    /// What the calendar wouldn't do, or said twice wasn't as it was: not asked again while it's the same.
    var refused: [ShapeID: CalendarChange] = [:]
    private var stale: [ShapeID: CalendarChange] = [:]
    /// What to say of a block whose calendar wouldn't take it, or a change to it.
    var trouble: [ShapeID: String] = [:]
    /// Those whose names are being typed: the calendar hears of a name once it's been left alone.
    var typed: Set<ShapeID> = []
    /// Those the step under way took off the hours, or that are copies.
    var left: Set<ShapeID> = []

    /// What the file remembers, with what has come since.
    func links(_ kept: [BlockLink]) -> [BlockLink] {
        guard !settled.isEmpty else { return kept }
        var links = Dictionary(kept.map { ($0.block, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, link) in settled { links[id] = link }
        return links.values.sorted { $0.block.description < $1.block.description }
    }

    mutating func take(_ answer: CalendarAnswer, to ask: BlockPlan.Ask, called calendar: String) {
        switch answer {
        case .done(let key):
            var link = ask.link
            link?.event = key?.text
            settled[ask.block] = .some(link)
            forget(ask.block)
        case .stale where stale[ask.block] != ask.change:
            stale[ask.block] = ask.change
        case .stale, .refused:
            refused[ask.block] = ask.change
            if case .remove = ask.change { return }
            let isNew = if case .make = ask.change { true } else { false }
            trouble[ask.block] = isNew ? CalendarWords.wasNotPut(on: calendar) : CalendarWords.wasNotChanged(on: calendar)
        }
    }

    /// Nothing the calendar said of a block before counts.
    mutating func forget(_ id: ShapeID) { (refused[id], stale[id], trouble[id]) = (nil, nil, nil) }
}

@MainActor
enum CalendarWords {
    static let putOn = "Put on Calendar"
    static let takeOff = "Take Off Calendar"
    static let access = "Calendar Access…"
    static func wasNotPut(on calendar: String) -> String { "\(calendar) didn’t take it" }
    static func wasNotChanged(on calendar: String) -> String { "\(calendar) didn’t take the change" }
}

extension CalendarBoard {
    /// Every block of the file's days that is on a calendar, as the file has it, and the board each is on.
    func blocks() -> (blocks: [BlockPlan.Block], boards: [ShapeID: BoardID]) {
        guard let editor else { return ([], [:]) }
        var blocks: [BlockPlan.Block] = [], boards: [ShapeID: BoardID] = [:]
        for day in span.days {
            guard let board = board(of: day) else { continue }
            for record in editor.file[board].shapes {
                guard let on = record.onCalendar, let slot = record[SlotProperty.self] else { continue }
                let isNamed = isNamed(record.kind), name = isNamed ? TitleProperty.folded(record[TitleProperty.self]) : nil
                blocks.append(BlockPlan.Block(id: record.id, when: MeetingTime(day: day, slot: slot), name: name, isNamed: isNamed, title: title(of: record), on: on,
                                              isHeld: editor.isReadOnly(board: BoardID(owner: record.id)), isBeingNamed: book.typed.contains(record.id)))
                boards[record.id] = board
            }
        }
        return (blocks, boards)
    }

    /// Whether a kind's shapes are called what the person says, and not what they are (a pull request).
    private func isNamed(_ kind: ShapeKind) -> Bool { editor?.registry.properties(for: kind).contains(TitleProperty.key) ?? false }

    /// What its event is called: its name, or what the table of contents calls one that isn't named by hand.
    private func title(of record: AnyShapeRecord) -> String {
        if isNamed(record.kind) { return TitleProperty.folded(record[TitleProperty.self]) ?? BlockPlan.unnamed }
        return editor?.tableOfContents?.name(of: record) ?? BlockPlan.unnamed
    }

    /// Writes what the calendar changed of the blocks, each on the board of the day it's on now, and answers the days that touched.
    func write(_ plan: BlockPlan, boards: [ShapeID: BoardID], in transaction: inout Transaction) -> Set<CivilDay> {
        var days: Set<CivilDay> = []
        for (id, block) in plan.changed.sorted(by: { $0.key.description < $1.key.description }) {
            guard var board = boards[id] else { continue }
            if let day = day(of: board) { days.insert(day) }
            if let home = self.board(of: block.when.day), home != board {
                guard transaction.move([id], from: board, to: home) else { continue }
                board = home
            }
            days.insert(block.when.day)
            transaction.update(id, on: board) { record in
                record[SlotProperty.self] = block.when.slot
                if block.isNamed, TitleProperty.folded(record[TitleProperty.self]) != block.name { record[TitleProperty.self] = block.name }
                record[OnCalendarProperty.self] = block.on
            }
        }
        for id in plan.off { if let board = boards[id] { transaction.update(id, on: board) { $0[OnCalendarProperty.self] = nil } } }
        return days
    }

    // MARK: By hand

    /// Whether a shape is a block of a day that isn't over, in a file that follows the calendar, and may be changed.
    private func isBlock(_ id: ShapeID, from first: CivilDay? = nil) -> Bool {
        guard let editor, isFollowing, let record = editor.file.record(id), record[SlotProperty.self] != nil, let board = editor.file.board(containing: id),
              keeps(board), let day = day(of: board), first.map({ day >= $0 }) ?? true else { return false }
        return !editor.isReadOnly(id)
    }

    /// Those of some shapes the person can put on a calendar now, or on another than they're on.
    public func canPutOn(_ ids: [ShapeID]) -> [ShapeID] { ids.filter { isBlock($0, from: hub.today) } }
    /// Those they can take off theirs.
    public func canTakeOff(_ ids: [ShapeID]) -> [ShapeID] { ids.filter { editor?.file.record($0)?.onCalendar != nil && isBlock($0) } }

    /// Which calendar a block is on.
    public func calendar(of id: ShapeID) -> OnCalendar? { editor?.file.record(id)?.onCalendar }

    public func putOn(_ calendar: CalendarName, _ ids: [ShapeID]) {
        let ids = canPutOn(ids).filter { self.calendar(of: $0)?.calendar != calendar.id }
        guard let editor, !ids.isEmpty else { return }
        ids.forEach { book.forget($0) }
        editor.transact(CalendarWords.putOn) { transaction in
            for id in ids { transaction.update(inFile: id) { $0[OnCalendarProperty.self] = OnCalendar(id, calendar) } }
        }
    }

    public func takeOff(_ ids: [ShapeID]) {
        let ids = canTakeOff(ids)
        guard let editor, !ids.isEmpty else { return }
        ids.forEach { book.forget($0) }
        editor.transact(CalendarWords.takeOff) { transaction in
            for id in ids { transaction.update(inFile: id) { $0[OnCalendarProperty.self] = nil } }
        }
    }

    /// What to say of a block the calendar wouldn't take, or whose change it wouldn't.
    public func trouble(of id: ShapeID) -> String? {
        _ = revision
        return book.trouble[id]
    }

    // MARK: As a step closes

    private struct Clearing: Hashable {}

    /// Has what a step leaves with no time, off the hours, or on a day that isn't the calendar's, say it's on no calendar, and a copy that it
    /// never was, in that step.
    func clear(after changes: ChangeSet) {
        guard let editor, span.first != nil, !changes.fromOutside, !changes.restoredStep, !changes.replacedDocument else { return }
        for ids in [changes.edited, changes.elsewhere] { book.left.formUnion(ids.filter(isLeft)) }
        guard !book.left.isEmpty else { return }
        editor.undoHistory.finishing(Clearing()) { [weak self] in
            guard let self, let editor = self.editor else { return }
            let left = self.book.left.filter(self.isLeft)
            self.book.left = []
            guard !left.isEmpty else { return }
            editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
                for id in left { transaction.update(inFile: id) { $0[OnCalendarProperty.self] = nil } }
            }
        }
    }

    private func isLeft(_ id: ShapeID) -> Bool {
        guard let file = editor?.file, let record = file.record(id), record[OnCalendarProperty.self] != nil else { return false }
        return record.onCalendar == nil || !(file.board(containing: id).map(keeps) ?? false)
    }
}
