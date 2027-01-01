import Canvas
import Observation
import Scheduling

/// What the day's drawing keeps for an editor: the hours the board shown draws, from the times of the few shapes on it that have one,
/// followed commit by commit, so no frame walks the board. It also says which day has been shown.
@MainActor
@Observable
final class DayHoursState {
    @ObservationIgnored private weak var editor: CanvasEditor?
    /// The board shown, and +1 for each change to the file's days: what the notice observes.
    private(set) var board: BoardID
    private(set) var revision = 0
    @ObservationIgnored private var slots: [ShapeID: Slot] = [:]
    /// The hours the board shown draws, if it's a day's.
    @ObservationIgnored private(set) var shown: ClosedRange<Int> = DayLayout.usualHours

    init(editor: CanvasEditor) {
        self.editor = editor
        board = editor.board
        read()
    }

    private static func slot(of record: AnyShapeRecord) -> Slot? {
        record[SlotProperty.self] ?? record.typed(as: MeetingCard.self)?.props.when?.slot
    }

    /// Nothing to keep of a board that isn't a day's, which most aren't.
    private var isDay: Bool { editor.map { $0.calendar?.day(of: $0.board) != nil } ?? false }

    private func read() {
        slots = [:]
        if let editor, isDay { for record in editor.document.shapes { slots[record.id] = Self.slot(of: record) } }
        shown = DayLayout.hours(of: Array(slots.values))
    }
}

extension DayHoursState: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if changes.fileValues.contains(CalendarSpanProperty.key) {
            revision += 1
            return read()
        }
        // The card the board shown is of is on another.
        if changes.replacedDocument || editor.board.owner.map(changes.elsewhere.contains) ?? false { return read() }
        guard isDay else { return }
        var touched = false
        for id in changes.removed where slots.removeValue(forKey: id) != nil { touched = true }
        for id in changes.edited {
            let slot = editor.document[id].flatMap(Self.slot)
            if slots[id] != slot {
                slots[id] = slot
                touched = true
            }
        }
        if touched { shown = DayLayout.hours(of: Array(slots.values)) }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        board = editor.board
        read()
    }

    /// A day's board says its day.
    func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if let day = editor.calendar?.day(of: editor.board) { editor.announce(DayWords.day(day)) }
    }
}

extension CanvasEditor {
    var dayHoursState: DayHoursState? { service(DayHoursState.self) }

    /// The hours of the board shown, if it's a day's.
    var dayHours: Hours? {
        guard let calendar, calendar.day(of: board) != nil, let state = dayHoursState else { return nil }
        return Hours(origin: DayLayout.origin, shown: state.shown)
    }

    /// Whether the board is one of the file's days, or its root, while the calendar is refused it.
    var showsAccessNotice: Bool {
        guard let calendar, calendar.isRefused else { return false }
        return board.isRoot || calendar.keeps(board)
    }
}
