import Boards
import Canvas
import Geometry
import Keyboard
import Selection
import SlashCommands
import SwiftUI

extension CanvasCommand {
    /// Go › Today (⌘T): the card of today, on the file's root; again, its board.
    public static let today: CanvasCommand = "today"
    /// View › Calendar Access…: System Settings, where a refused calendar is let in.
    public static let calendarAccess: CanvasCommand = "calendarAccess"
}

extension PluginRegistrar {
    /// A day's hours on its board: the lines and the time now, drawn under everything, and what the board's area is with
    /// them, and the notice that the calendar is refused.
    public mutating func dayHours() {
        service { DayHoursState(editor: $0) }
        overlay(DayHoursOverlay())
        overlay(NowLineOverlay())
        boardArea { board, editor in DayHoursArea.of(board, in: editor) }
        hostOverlay(alignment: .bottom) { editor, exit in CalendarNotice(editor: editor, onExit: exit) }
        command(.calendarAccess, title: HoursStyle.accessCommand, in: ViewMenu.Panels.self,
                isEnabled: { $0.editor.showsAccessNotice }) { $0.editor.calendar?.hub.askForAccess() }
    }

    /// Today: the command and its key, and `/today` in the command bar, only in a file of several days that has today in it.
    public mutating func today() {
        command(.today, title: HoursStyle.todayCommand, in: NavigationSection.self, shortcut: KeyChord("t", .command), runs: .betweenPresses,
                isEnabled: { $0.editor.todaysCard != nil }) { $0.editor.goToToday() }
        selectionSlashCommand(SelectionSlashCommand.atOnce("today", when: { _, editor in editor.todaysCard != nil }) { _, _, editor in
            editor.perform(.today)
        })
    }
}

extension CanvasEditor {
    /// Today's card, on the root of a file of several days that has today; nil in any other.
    var todaysCard: ShapeID? {
        guard let calendar else { return nil }
        let span = calendar.span
        guard !span.isOneDay, span.contains(calendar.today) else { return nil }
        let id = CalendarID.day(calendar.today)
        return file.record(id) == nil ? nil : id
    }

    /// To the root and today's card, selected and in view, as one step back; already there, into it.
    func goToToday() {
        guard let id = todaysCard else { return }
        if board.isRoot, selectedShapeIDs == [id], let frame = shapeContext.bounds(of: [id]),
           cameraTarget.toWorld(unobscuredViewport).contains(frame) {
            openBoard(of: id)
        } else {
            goTo([id])
        }
    }
}
