import Canvas
import CoreGraphics
import Foundation
import Observation
import Scheduling
import Titles

/// An editor's own reading of the calendar: which days its file is of, what the calendar says of each meeting's card, and the cards brought
/// to it (`MeetingPlan`), from outside the file (`editor.fromOutside`). Lends it to the kit's drawing, panels and commands
/// (`editor.calendar`).
///
/// A file follows the calendar from when somebody first sees it until its last day is over: the first reading after that is its last, and
/// says so (`CalendarSpan.heard`). What a reading changes is written then and there, and the file saved for it, if it's on disk: what the
/// calendar said on the day is what the file is kept for, and it may not say it later, or to another Mac. A reading that changes nothing
/// writes nothing, so a file that is only opened stays as it was.
@MainActor
@Observable
public final class CalendarBoard {
    @ObservationIgnored public let hub: CalendarHub
    @ObservationIgnored weak var editor: CanvasEditor?
    /// +1 each time what a card here says may have changed: what a view of one observes.
    public private(set) var revision = 0

    /// Its hold on the hub: from when it's first on screen.
    @ObservationIgnored private var lease: CalendarLease?
    @ObservationIgnored private var tick: ScheduledTask?
    /// The meetings are to be brought to the last reading, in a turn of their own or once nobody is at work on the file.
    @ObservationIgnored private var bringing: ScheduledTask?
    @ObservationIgnored private var isWriting = false
    /// The meetings' cards nothing could write at the last look (`isHeld`): one that no longer is, is brought up to date.
    @ObservationIgnored private var held: Set<ShapeID> = []
    /// What the calendar has said of the file's blocks since it was last written.
    var book: BlockBook {
        get { kept }
        set {
            let changed = newValue.trouble != kept.trouble
            kept = newValue
            if changed { said() }
        }
    }
    @ObservationIgnored private var kept = BlockBook()
    @ObservationIgnored private var typing: ScheduledTask?
    /// A view has said whether it's on screen, which may be before it has a size.
    @ObservationIgnored private var hasView = false
    /// The days drawn on the file's boards that the calendar doesn't keep (`CalendarID.keeps`), an agent's or a copy, and which each is of:
    /// followed commit by commit, so nothing walks the file for them.
    @ObservationIgnored public private(set) var drawnDays: [ShapeID: CivilDay] = [:]

    public init(hub: CalendarHub, editor: CanvasEditor) {
        self.hub = hub
        self.editor = editor
        now = hub.now
        findDrawnDays()
    }

    isolated deinit {
        tick?.cancel()
        bringing?.cancel()
        typing?.cancel()
        if let lease { hub.release(lease) }
    }

    /// The days the file is of; none (`first` nil) for any other file.
    public var span: CalendarSpan { editor?.file[CalendarSpanProperty.self] ?? CalendarSpanProperty.defaultValue }

    /// The moment the boards here are drawn at, a minute at a time while the editor is on screen: what's past, and where the line of the time
    /// now is.
    public private(set) var now: Date = .distantPast
    public var today: CivilDay { CivilDay(of: now, in: hub.calendar) }
    /// `now`, as a minute of `today`.
    public var minute: Int { EventPiece.minute(of: now, in: hub.calendar) }

    /// Whether the file is of some days, and still follows the calendar.
    public var isFollowing: Bool { span.isFollowing(in: hub.calendar) }

    /// The day a board is of: the root of a file of one day, and any day's card's, one drawn on an ordinary board too; nil for any other
    /// board, a meeting's among them.
    public func day(of board: BoardID) -> CivilDay? {
        guard let editor else { return nil }
        guard let owner = board.owner else {
            let span = span
            return span.isOneDay ? span.first : nil
        }
        return editor.file.record(owner)?.typed(as: DayCard.self)?.props.day
    }

    /// Whether a board is that of a day the file is of, which the calendar's meetings are on and whose blocks can be on a calendar: never the
    /// board of a day somebody drew, or of a copy.
    public func keeps(_ board: BoardID) -> Bool { day(of: board).map { self.board(of: $0) == board } ?? false }

    /// The board of a day of the file.
    public func board(of day: CivilDay) -> BoardID? {
        let span = span
        guard span.contains(day) else { return nil }
        return span.isOneDay ? .root : BoardID(owner: CalendarID.day(day))
    }

    /// The meetings on a day's board, those off the calendar too, by when they are.
    public func meetings(on day: CivilDay) -> [ShapeRecord<MeetingCard>] {
        guard let editor, let board = board(of: day) else { return [] }
        return Self.byTime(editor.file[board].shapes.compactMap { $0.kind == MeetingCard.kind ? $0.typed(as: MeetingCard.self) : nil })
    }

    /// A board's hours, with what is on them; nil for a board that isn't a day's.
    public func hours(on board: BoardID) -> Hours? {
        guard let editor, day(of: board) != nil else { return nil }
        return Self.hours(on: editor.file[board])
    }

    private static func hours(on board: CanvasDocument) -> Hours {
        // The calendar's meetings, and those off it (which `DayLayout` counts while they're in place): a copy somebody pasted takes no hour.
        let meetings = board.shapes.compactMap { record -> MeetingCard? in
            guard record.kind == MeetingCard.kind, let card = record.typed(as: MeetingCard.self)?.props, card.off != nil || CalendarID.keeps(record) else { return nil }
            return card
        }
        return DayLayout.board(of: meetings, slots: board.shapes.compactMap { $0[SlotProperty.self] })
    }

    /// The meeting whose board it is; nil for any other board.
    public func meeting(on board: BoardID) -> ShapeRecord<MeetingCard>? {
        board.owner.flatMap { editor?.file.record($0)?.typed(as: MeetingCard.self) }
    }

    /// What the calendar says of a meeting's card now, in a file whose days are over too, which it no longer changes; nil where it isn't known:
    /// no access, a calendar left out, or a meeting that's off it.
    public func event(of meeting: ShapeID) -> CalendarEvent? {
        _ = revision
        guard lease != nil, let card = editor?.file.record(meeting)?.typed(as: MeetingCard.self)?.props, card.off == nil else { return nil }
        return hub.event(ofKey: card.event)
    }

    /// Whether the file is of some days and the person has refused the app their calendar, so it follows nothing.
    public var isRefused: Bool { isFollowing && hub.access == .refused }

    // MARK: Asking

    /// Whether somebody can see the file: it's in a window that shows, not in one made to draw a picture or to run a command.
    private var isSeen: Bool { editor.map { !$0.answersAtOnce && (hasView || $0.viewportSize != .zero) && $0.isOnScreen } ?? false }

    /// The file came into view, or what it is of changed: says what it wants of the calendar, and brings it to the last reading where that
    /// answers it. `again`: false after a round that wrote nothing, which has no other to make unless something else is wanted: a write that
    /// was refused would come round without end.
    private func ask(again: Bool = true) {
        guard let editor, !editor.answersAtOnce else { return }
        let span = span
        guard let first = span.first, let last = span.last else {
            if let lease { hub.release(lease) }
            lease = nil
            return
        }
        if lease == nil {
            guard isSeen else { return }
            // The hub's word is told as it comes, some of it while a commit or a layout is under way: what is written waits its turn.
            lease = hub.lease(scheduler: editor.scheduler) { [weak self] in self?.heard($0) }
        }
        guard let lease else { return }
        let calendar = hub.calendar, isFollowing = span.isFollowing(in: calendar), end = (last + 1).start(in: calendar)
        var want = CalendarWant(from: first.start(in: calendar), to: end, mayAsk: isFollowing)
        for (_, _, card) in cards() { want.also.formUnion(EventPiece.events(ofKey: card.event)) }
        want.also.formUnion(links.compactMap { $0.event.map(EventKey.init) })
        if isFollowing, hub.now >= end { want.since = end }
        let asked = lease.want
        hub.want(want, on: lease)
        // Something in it another file has asked for already.
        if isFollowing, again || want != asked, hub.has(want) { bring() }
    }

    private func heard(_ news: CalendarNews) {
        switch news {
        case .reading(let isNew):
            if isNew { said() }
            bring()
        case .access: said()
        case .time:
            timePassed()
            // Days begin at another time in another time zone.
            ask()
        }
    }

    /// What the cards say may have changed, with nothing written: whose meeting it is and where are the calendar's own.
    private func said() {
        revision += 1
        guard let editor else { return }
        editor.setNeedsDisplay()
    }

    // MARK: The time

    /// Whether the board shown is drawn by the time now: the days all together, today's, or that of a meeting of today's.
    private var showsToday: Bool {
        guard let editor else { return false }
        // One drawn is, by its card or by its own board.
        let today = today
        if drawnDays.contains(where: { $0.value == today && ($0.key == editor.board.owner || editor.document[$0.key] != nil) }) { return true }
        guard span.contains(today) else { return false }
        if editor.board.isRoot { return true }
        return span.isOneDay ? meeting(on: editor.board) != nil : editor.boardPath.contains { day(of: $0) == today }
    }

    /// Waits for the next moment that changes what's drawn: the next minute where today is shown, else the next day, for as long as days
    /// matter here.
    private func setTick() {
        tick?.cancel()
        tick = nil
        guard let editor, isSeen, let last = [span.last, drawnDays.values.max()].compactMap({ $0 }).max() else { return }
        let moment = hub.now, delay: TimeInterval
        if showsToday {
            delay = 60 - moment.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        } else if today <= last || isFollowing {
            delay = (hub.today + 1).start(in: hub.calendar).timeIntervalSince(moment)
        } else {
            return
        }
        // A hair late, so it's the next minute by any clock.
        tick = editor.scheduler.schedule(after: .seconds(max(delay, 0) + 0.02)) { [weak self] in self?.timePassed() }
    }

    private func timePassed() {
        let day = today
        now = hub.now
        setTick()
        editor?.setNeedsDisplay()
        let isOver = lease?.want.map { $0.since == nil && now >= $0.to && isFollowing } ?? false
        if today != day || isOver { ask() }
    }

    // MARK: Days drawn

    private func findDrawnDays() {
        drawnDays = [:]
        guard let file = editor?.file else { return }
        for board in file.everyBoard { for record in file[board].shapes { drawnDays[record.id] = Self.drawnDay(record) } }
    }

    private static func drawnDay(_ record: AnyShapeRecord?) -> CivilDay? {
        guard let record, record.kind == DayCard.kind, !CalendarID.keeps(record) else { return nil }
        return record.typed(as: DayCard.self)?.props.day
    }

    private func followDrawnDays(_ changes: ChangeSet) {
        let before = drawnDays
        if changes.replacedDocument {
            findDrawnDays()
        } else {
            guard let file = editor?.file else { return }
            for id in changes.edited.union(changes.removed).union(changes.elsewhere) {
                let day = Self.drawnDay(file.record(id))
                if day != drawnDays[id] { drawnDays[id] = day }
            }
        }
        guard drawnDays != before else { return }
        // Nothing has waited for the next day in a file with none till now, and it may have come.
        if !isFollowing { now = hub.now }
        setTick()
    }

    // MARK: Following

    /// The calendar's own meetings of the file, with the board each is on: its day's, but for one off the calendar that somebody has moved.
    private func cards() -> [(id: ShapeID, board: BoardID, props: MeetingCard)] {
        guard let file = editor?.file else { return [] }
        return file.everyBoard.flatMap { board in
            file[board].shapes.compactMap { record in
                guard record.kind == MeetingCard.kind, let props = record.typed(as: MeetingCard.self)?.props, CalendarID.meeting(made: props.made) == record.id else { return nil }
                return (record.id, board, props)
            }
        }
    }

    /// Whether nothing can write a meeting's card: it's locked, or in or on something that is, which is to say its own board can't change.
    private func isHeld(_ card: ShapeID) -> Bool { editor?.isReadOnly(board: BoardID(owner: card)) ?? false }

    /// Brings the meetings to the last reading, in a turn of its own; asked again before then, it is once.
    private func bring(after delay: Duration = .zero) {
        guard let editor, lease != nil, bringing == nil, isFollowing else { return }
        bringing = editor.scheduler.schedule(after: delay) { [weak self] in
            self?.bringing = nil
            self?.bringNow()
        }
    }

    private func bringNow() {
        guard let editor, let want = lease?.want, let reading = hub.reading, hub.has(want), isFollowing, editor.registry.definition(for: MeetingCard.kind) != nil else { return }
        // Somebody is in the middle of a drag, a key or a command: what they do comes first.
        guard editor.canTakeFromOutside else { return bring(after: .milliseconds(250)) }
        let calendar = hub.calendar, span = span, cards = cards(), file = editor.file
        // The blocks first: an event that is one is no meeting here.
        let (blocks, boards) = blocks()
        let closed = Set(span.days.filter { day in self.board(of: day).map { editor.isReadOnly(board: $0) } ?? false })
        let blockPlan = BlockPlan.changes(blocks: blocks, links: links, reading: reading, span: span, closed: closed, refused: book.refused,
                                          meetings: Set(cards.flatMap { EventPiece.events(ofKey: $0.props.event) }), in: calendar)
        var meetings = reading
        meetings.events.removeAll { blockPlan.events.contains($0.key) }
        var slots = span.days.reduce(into: [CivilDay: [Slot]]()) { slots, day in
            if let board = board(of: day) { slots[day] = file[board].shapes.compactMap { blockPlan.changed[$0.id] == nil ? $0[SlotProperty.self] : nil } }
        }
        for block in blockPlan.changed.values { if let slot = block.when.slot { slots[block.when.day, default: []].append(slot) } }
        held = Set(cards.lazy.map(\.id).filter(isHeld))
        func changes(used: Set<ShapeID>) -> MeetingPlan {
            MeetingPlan.changes(cards: cards.map { .init(id: $0.id, props: $0.props, isUsed: used.contains($0.id), isHeld: held.contains($0.id)) }, span: span, reading: meetings,
                                slots: slots, in: calendar)
        }
        // Whether a card is used matters only where its meeting is gone, and takes a look around the file to say.
        var plan = changes(used: [])
        if !plan.removed.isEmpty { plan = changes(used: used(among: plan.removed)) }
        let missing = span.isOneDay || editor.registry.definition(for: DayCard.kind) == nil ? [] : span.days.filter { file.record(CalendarID.day($0)) == nil }
        let writable = cards.filter { !plan.removed.contains($0.id) && !held.contains($0.id) }
        let bare = editor.registry.definition(for: MeetingDetails.kind) == nil ? [] : writable.filter { file.record(CalendarID.details(made: $0.props.made)) == nil }.map(\.props.made)
        let isOver = span.end(in: calendar).map { reading.moment >= $0 } ?? false
        let isLinked = file[BlockLinksProperty.self] == blockPlan.links
        guard !plan.isEmpty || !missing.isEmpty || !bare.isEmpty || isOver || !isLinked || !blockPlan.changed.isEmpty || !blockPlan.off.isEmpty else {
            book.settled = [:]
            // One whose name was typed and typed back, or that asks for what it asked before the file closed.
            return write(blockPlan.asks)
        }

        isWriting = true
        let before = editor.revision
        editor.fromOutside(worthSaving: true) {
            editor.transact { transaction in
                for day in missing.reversed() { transaction.put(AnyShapeRecord(ShapeRecord(id: CalendarID.day(day), DayCard(frame: WeekLayout.frame(of: day, in: span), day: day))), on: .root) }
                let days = write(blockPlan, boards: boards, in: &transaction)
                write(plan, cards: cards, bare: bare, days: days, in: &transaction)
                if !isLinked { transaction.setFileValue(BlockLinksProperty.self, to: blockPlan.links) }
                var span = span
                span.heard = Date(timeIntervalSince1970: reading.moment.timeIntervalSince1970.rounded(.down))
                span.zone = calendar.timeZone.identifier
                transaction.setFileValue(CalendarSpanProperty.self, to: span)
            }
        }
        isWriting = false
        revision += 1
        // What isn't remembered isn't asked: an event the file knows nothing of would come back as a meeting.
        if editor.file[BlockLinksProperty.self] == blockPlan.links {
            book.settled = [:]
            write(blockPlan.asks)
        }
        // Its cards may be of other events now, or it's over.
        ask(again: editor.revision != before)
        setTick()
    }

    /// What the file remembers of its blocks' events, with what the calendar has said since.
    private var links: [BlockLink] { book.links(editor?.file[BlockLinksProperty.self] ?? []) }

    /// Has the calendar written to for the file's blocks. What comes of it is in the file with the reading after.
    private func write(_ asks: [BlockPlan.Ask]) {
        hub.write(asks) { [weak self] ask, answer in
            guard let self else { return }
            self.book.take(answer, to: ask, called: self.calendar(of: ask.block)?.name ?? "")
        }
    }

    /// Makes a plan's changes. `bare`: the meetings (`made`) whose boards don't have what the calendar says of them. `days`: those the blocks'
    /// own changes touched.
    private func write(_ plan: MeetingPlan, cards: [(id: ShapeID, board: BoardID, props: MeetingCard)], bare: [String], days: Set<CivilDay>, in transaction: inout Transaction) {
        var days = days, retimed = Set(plan.added.keys)
        func touch(_ card: MeetingCard) { if let day = card.when?.day { days.insert(day) } }
        transaction.delete(inFile: plan.removed)
        for (id, board, old) in cards {
            if plan.removed.contains(id) { touch(old) }
            guard let new = plan.changed[id] else { continue }
            touch(old)
            touch(new)
            // One that's on the calendar is on its day's board, wherever it was taken while it wasn't.
            var there = board
            if new.off == nil, let day = new.when?.day, let home = self.board(of: day), home != board, transaction.move([id], from: board, to: home) { there = home }
            transaction.update(id, on: there, as: MeetingCard.self) { $0.props = new }
            if new.when != old.when { retimed.insert(id) }
        }
        for (id, card) in plan.added.sorted(by: { ($0.value.when?.text ?? "", $0.value.name, $0.value.made) < ($1.value.when?.text ?? "", $1.value.name, $1.value.made) }) {
            guard let day = card.when?.day, let board = board(of: day) else { continue }
            touch(card)
            transaction.put(AnyShapeRecord(ShapeRecord(id: id, card)), on: board)
        }
        if editor?.registry.definition(for: MeetingDetails.kind) != nil {
            for made in bare + plan.added.values.map(\.made).sorted() {
                transaction.put(AnyShapeRecord(ShapeRecord(id: CalendarID.details(made: made), MeetingDetails(frame: MeetingLayout.details, made: made))),
                                on: BoardID(owner: CalendarID.meeting(made: made)))
            }
        }
        for day in days.sorted() {
            guard let board = board(of: day) else { continue }
            putInOrder(retimed, on: board, in: &transaction)
            // What somebody planned on a day goes beside its meetings, where they are now.
            transaction.placeScheduled(on: board, in: Self.hours(on: transaction.contents(of: board)))
        }
    }

    /// Has a day's meetings from the front of the board to the back by when they are, as the table of contents lists a board: each of `ids`,
    /// new or at another time, goes just over the next after it. What somebody put over a meeting stays over it.
    private func putInOrder(_ ids: Set<ShapeID>, on board: BoardID, in transaction: inout Transaction) {
        let meetings = Self.byTime(transaction.contents(of: board).shapes.compactMap { $0.kind == MeetingCard.kind ? $0.typed(as: MeetingCard.self) : nil }).map(\.id)
        for (index, id) in meetings.enumerated().reversed() where ids.contains(id) {
            if index + 1 < meetings.count {
                transaction.move(id, above: meetings[index + 1], on: board)
            } else if let earlier = meetings[..<index].last(where: { !ids.contains($0) }) {
                transaction.move(id, below: earlier, on: board)
            }
        }
    }

    private static func byTime(_ meetings: [ShapeRecord<MeetingCard>]) -> [ShapeRecord<MeetingCard>] {
        func key(_ card: MeetingCard) -> (Int, Int, String) { (card.when?.slot?.start ?? -1, card.when?.slot?.end ?? 0, card.name) }
        return meetings.sorted { key($0.props) < key($1.props) }
    }

    /// Those of some meetings that stay whatever the calendar does with them: something is on their boards but what the calendar says, or
    /// was, and would come back to them with an undo or a redo; something names them or is bound to them; or somebody is on their boards.
    private func used(among ids: Set<ShapeID>) -> Set<ShapeID> {
        guard let editor else { return [] }
        let file = editor.file, registry = editor.registry
        var used = ids.filter { id in
            let board = BoardID(owner: id)
            return editor.boardPath.contains(board) || editor.undoHistory.needsBoard(of: id) || file[board].shapes.contains { !CalendarID.keeps($0) }
        }
        for board in file.everyBoard where used.count < ids.count {
            let shapes = file[board], context = ShapeContext(document: shapes, registry: registry)
            for record in shapes.shapes {
                if registry.referencingKinds.contains(record.kind) { used.formUnion(record.boundShapes(in: context).filter(ids.contains)) }
                record.forEachNamingValue(in: registry) { _, value in
                    _ = value.renamingShapes { name in
                        if ids.contains(name) { used.insert(name) }
                        return nil
                    }
                }
            }
        }
        return used
    }
}

extension Transaction {
    /// `insert(_:)` on whichever board, for a shape the file doesn't have.
    fileprivate mutating func put(_ record: AnyShapeRecord, on board: BoardID) {
        guard self.board(containing: record.id) == nil else { return }
        if board == self.board { insert(record) } else { insert(record, on: board) }
    }
}

extension CalendarBoard: EditorService {
    public func onScreenDidChange(in _: CanvasEditor) {
        hasView = true
        if !isSeen, typing != nil { finishTyping() }
        // What the time does while nobody is looking is caught up with.
        if isSeen { timePassed() } else { setTick() }
        if lease == nil { ask() }
    }

    public func documentDidChange(_ changes: ChangeSet, in _: CanvasEditor) {
        followDrawnDays(changes)
        guard !isWriting else { return }
        clear(after: changes)
        if lease != nil { follow(names: changes) }
        if changes.replacedDocument || changes.fileValues.contains(CalendarSpanProperty.key) {
            follow()
        } else if lease != nil, changes.restoredStep || concerns(changes) || held.contains(where: { !isHeld($0) }) {
            bring()
        }
    }

    public func boardDidChange(_ change: BoardChange, in _: CanvasEditor) {
        if change.isFileReplaced {
            findDrawnDays()
            return follow()
        }
        // A meeting that went while its board was shown stayed for that.
        bring()
        setTick()
    }

    /// A block's name goes to the calendar once it has been left alone a moment, not a letter at a time.
    private func follow(names changes: ChangeSet) {
        guard !changes.fromOutside, !changes.restoredStep, let file = editor?.file else { return }
        let named = changes.edited.union(changes.elsewhere).filter { id in
            guard let now = file.record(id), now.onCalendar != nil, let before = changes.before(id) else { return false }
            return before[TitleProperty.self] != now[TitleProperty.self]
        }
        guard !named.isEmpty else { return }
        book.typed.formUnion(named)
        typing?.cancel()
        typing = editor?.scheduler.schedule(after: .milliseconds(800)) { [weak self] in self?.finishTyping() }
    }

    private func finishTyping() {
        typing?.cancel()
        typing = nil
        book.typed = []
        bring()
    }

    /// Another file, or a file of other days.
    private func follow() {
        ask()
        bring()
        setTick()
    }

    /// Whether a commit touched a card of the calendar's, or something planned on a day, which may show other hours for it.
    private func concerns(_ changes: ChangeSet) -> Bool {
        guard let file = editor?.file else { return false }
        func concerns(_ record: AnyShapeRecord?) -> Bool {
            guard let record else { return false }
            return record.kind == MeetingCard.kind || record.kind == DayCard.kind || record.kind == MeetingDetails.kind || record[SlotProperty.self] != nil
        }
        return changes.shapeIDs.union(changes.elsewhere).contains { concerns(file.record($0)) || concerns(changes.before($0)) }
    }
}

extension CanvasEditor {
    /// What the calendar says for this editor's file; nil where the app has no calendar.
    public var calendar: CalendarBoard? { service(CalendarBoard.self) }
}
