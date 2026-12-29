import AppKit
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import SwiftUI
import TestKit

/// A registry whose hub reads a pretend calendar, at a moment in the week's time zone.
@MainActor private func registry(at moment: Date) throws -> Registry {
    let zone = Week.zone
    let hub = CalendarHub(source: PretendCalendar(), clock: { moment }, zone: { zone }, open: { _ in })
    return try Registry(plugins: kitPlugins(hub))
}

/// The file `new` makes, started as the app starts one.
@MainActor private func started(_ new: NewFile, _ registry: Registry) -> CanvasEditor {
    let editor = CanvasEditor(registry: registry, file: CanvasFile(), scheduler: ManualScheduler())
    editor.start(new)
    return editor
}

@MainActor private func made(_ title: String, at moment: Date) throws -> (name: String, editor: CanvasEditor) {
    let registry = try registry(at: moment)
    let item = try require(registry.newFiles.first { $0.title == title })
    let new = try require(item.file?())
    expectEqual(new.kits, [CalendarKit.id])
    return (new.name, started(new, registry))
}

@MainActor private func days(_ editor: CanvasEditor) -> [ShapeRecord<DayCard>] {
    editor.file[.root].shapes.compactMap { $0.typed(as: DayCard.self) }.sorted { $0.props.day! < $1.props.day! }
}

/// The span, the cards and where they are, as `span` has them.
@MainActor private func expectFile(_ editor: CanvasEditor, of first: String, _ count: Int, file: StaticString = #fileID, line: UInt = #line) {
    let span = CalendarSpan(first: CivilDay(first)!, count: count)
    expectEqual(editor.file[CalendarSpanProperty.self], span, file: file, line: line)
    expect(editor.kits.contains(CalendarKit.id), "the kit is on", file: file, line: line)
    let cards = days(editor)
    expectEqual(cards.map { $0.props.day! }, span.isOneDay ? [] : span.days, file: file, line: line)
    for card in cards {
        expectEqual(card.id, CalendarID.day(card.props.day!), file: file, line: line)
        expectEqual(card.props.frame, WeekLayout.frame(of: card.props.day!, in: span), file: file, line: line)
    }
    expect(!editor.undoHistory.canUndo, "how it starts is no step", file: file, line: line)
}

/// A store of the length chosen last that is memory alone.
@MainActor private final class Kept {
    var weeks: Int?
    var lengths: SprintLengths { SprintLengths(read: { self.weeks }, write: { self.weeks = $0 }) }
}

/// The form in a window never shown, as the app's small window hosts it.
@MainActor private final class FormRig {
    let kept: Kept
    var made: [NewFile?] = []
    let window: NSWindow
    let hosting: NSHostingView<SprintForm>

    init(today: String = "2026-12-28", last: Int? = nil) {
        let kept = Kept()
        kept.weeks = last
        self.kept = kept
        final class Done { var handler: (NewFile?) -> Void = { _ in } }
        let done = Done()
        hosting = NSHostingView(rootView: SprintForm(today: CivilDay(today)!, zone: Week.zone, kit: CalendarKit.id, lengths: kept.lengths) { done.handler($0) })
        window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        done.handler = { [unowned self] in made.append($0) }
        window.settle()
    }

    /// The span of the file the form made.
    func span() throws -> CalendarSpan {
        let new = try require(made.last ?? nil)
        let editor = started(new, try registry(at: Week.at(Week.monday, "09:00")))
        return editor.file[CalendarSpanProperty.self]
    }
}

@MainActor let fileTests = Suite("New from Calendar", [
    test("The menu has Today, This Week and Sprint…, and only the last asks first") {
        let items = try registry(at: Week.at(Week.monday, "09:00")).newFiles
        expectEqual(items.map { "\($0.menu) › \($0.title)" }, ["New from Calendar › Today", "New from Calendar › This Week", "New from Calendar › Sprint…"])
        expectEqual(items.map { $0.form != nil }, [false, false, true])
    },
    test("Today is a file of one day, whose hours are its root, with no day cards") {
        let (name, editor) = try made("Today", at: Week.at(Week.monday, "09:00"))
        expectEqual(name, "Mon 28 Dec 2026")
        expectFile(editor, of: "2026-12-28", 1)
    },
    test("This Week is Monday to Sunday of the week today is in, a card a day") {
        let (name, editor) = try made("This Week", at: Week.at(Week.monday + 2, "09:00"))
        expectEqual(name, "Week of 28 Dec 2026")
        expectFile(editor, of: "2026-12-28", 7)
    },
    test("On a Sunday This Week is the week it ends, to the last minute of it") {
        let (name, editor) = try made("This Week", at: Week.at(Week.monday + 6, "23:59"))
        expectEqual(name, "Week of 28 Dec 2026")
        expectFile(editor, of: "2026-12-28", 7)
        expectEqual(try made("Today", at: Week.at(Week.monday + 6, "23:59")).name, "Sun 3 Jan 2027")
    },
    test("At New Year the week keeps its Monday's year, and a day its own") {
        let (name, editor) = try made("This Week", at: Week.at(CivilDay("2027-01-01")!, "00:00"))
        expectEqual(name, "Week of 28 Dec 2026")
        expectFile(editor, of: "2026-12-28", 7)
        expectEqual(try made("Today", at: Week.at(CivilDay("2027-01-01")!, "00:00")).name, "Fri 1 Jan 2027")
    },
    test("Over a change of clocks every day is there once, in its place") {
        // New York puts its clocks on at 2 am on Sunday 14 March 2027.
        let (_, spring) = try made("This Week", at: Week.at(CivilDay("2027-03-14")!, "12:00"))
        expectFile(spring, of: "2027-03-08", 7)
        let (_, after) = try made("This Week", at: Week.at(CivilDay("2027-03-15")!, "00:00"))
        expectFile(after, of: "2027-03-15", 7)
        // And back on Sunday 1 November 2026.
        let (_, autumn) = try made("This Week", at: Week.at(CivilDay("2026-11-01")!, "23:30"))
        expectFile(autumn, of: "2026-10-26", 7)
    },
    test("The sprint starts on this week's Monday up to Wednesday, and next week's from Thursday") {
        for offset in 0..<7 {
            let choice = SprintChoice(today: Week.monday + offset, last: nil)
            expectEqual(choice.start, offset < 3 ? Week.monday : Week.monday + 7, "day \(offset)")
            expectEqual(choice.weeks, 2)
        }
        expectEqual(SprintChoice(today: Week.monday, last: 3).weeks, 3)
        expectEqual(SprintChoice(today: Week.monday, last: 9).weeks, 2, "not one of the lengths")
        expectEqual(SprintChoice(today: Week.monday, last: nil).dates, "28 Dec – 10 Jan")
    },
    test("The start's date is written as this Mac writes dates") {
        let rig = FormRig()
        let picker = try require(rig.hosting.descendants(NSDatePicker.self).first)
        expectEqual(picker.locale?.identifier, Locale.current.identifier)
        expectEqual(picker.calendar?.identifier, .gregorian)
    },
    test("Return makes the file the form says, and keeps its length for next time") {
        let rig = FormRig(last: 3)
        rig.window.pressReturn()
        rig.window.spin(until: { !rig.made.isEmpty })
        expectEqual(rig.made.count, 1)
        expectEqual(try require(rig.made[0]).name, "Sprint 28 Dec – 17 Jan 2027")
        expectEqual(try require(rig.made[0]).kits, [CalendarKit.id])
        expectEqual(try rig.span(), CalendarSpan(first: Week.monday, count: 21))
        expectEqual(rig.kept.weeks, 3)
    },
    test("Escape makes none, and keeps no length") {
        let rig = FormRig()
        rig.window.press(Chord("4", .command))
        rig.window.settle()
        rig.window.pressEscape()
        rig.window.spin(until: { !rig.made.isEmpty })
        expectEqual(rig.made.count, 1)
        expect(rig.made[0] == nil, "no file")
        expectEqual(rig.kept.weeks, nil)
    },
    test("⌘1 to ⌘4 say the weeks wherever the keyboard is, and the arrows change the start's date") {
        for weeks in 1...4 {
            let rig = FormRig()
            rig.window.press(Chord(Character("\(weeks)"), .command))
            rig.window.settle()
            rig.window.pressReturn()
            rig.window.spin(until: { !rig.made.isEmpty })
            expectEqual(try rig.span(), CalendarSpan(first: Week.monday, count: weeks * 7))
        }
        let rig = FormRig()
        rig.window.spin(until: { rig.window.firstResponder is NSDatePicker })
        rig.window.press(.up)
        rig.window.settle()
        rig.window.pressReturn()
        rig.window.spin(until: { !rig.made.isEmpty })
        expect(try rig.span().first != Week.monday, "another day")
    },
    test("A sprint may start on any day: its days are in their weeks' places and none lies on another") {
        for offset in 0..<7 {
            var choice = SprintChoice(today: Week.monday, last: nil)
            choice.start = Week.monday + offset
            let span = choice.span
            expectEqual(span, CalendarSpan(first: Week.monday + offset, count: 14))
            let frames = span.days.map { WeekLayout.frame(of: $0, in: span) }
            for a in frames.indices { for b in frames.indices where a < b { expect(!frames[a].intersects(frames[b]), "\(offset): \(a) on \(b)") } }
        }
    },
    test("By keys: the date has the keyboard, and Tab goes round the form's stops and back, each shown and named") {
        let rig = FormRig()
        rig.window.spin(until: { rig.window.firstResponder is NSDatePicker })
        let walk = KeyWalk(rig.window)
        let start = walk.focus
        expect(start.label != nil && start.role != nil, "named: \(start) \(start.role ?? "-") \(start.label ?? "-")")
        if walk.keyboardNavigation {
            let cycle = walk.expectCycle(inOrder: [start.id])
            expect(cycle.stops.count >= 4, "the date, the weeks, Cancel and Create: \(cycle.ids)")
            expect(cycle.stops.allSatisfy { $0.label != nil && $0.role != nil }, "\(cycle.stops.map { "\($0.id) \($0.role ?? "-") \($0.label ?? "-")" })")
        }
    },
])

/// The calendars' pane in a window never shown.
@MainActor private final class PaneRig {
    final class State {
        var asked = 0
        var shown: [String] = []
    }
    let state = State()
    let window: NSWindow
    let hosting: NSHostingView<CalendarSettingsPane>

    init(access: CalendarAccess?, calendars: [CalendarName] = [], hidden: Set<String> = []) {
        let state = state
        hosting = NSHostingView(rootView: CalendarSettingsPane(access: access, calendars: calendars, hidden: hidden, ask: { state.asked += 1 },
                                                               show: { state.shown.append("\($0.id) \($1)") }))
        window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.settle()
    }
}

private let holidays = CalendarName(id: "s", title: "Holidays", color: "#CC73E1", isSubscribed: true)

@MainActor let paneTests = Suite("The Calendar pane", [
    test("It's one of the Settings window's panes") {
        expectEqual(try registry(at: Week.at(Week.monday, "09:00")).settingsPanes.map(\.title), ["Calendar"])
    },
    test("By keys: the list has the keyboard, the arrows go through the calendars and Space shows one or leaves it out") {
        let rig = PaneRig(access: .allowed, calendars: [Week.work, Week.home, holidays], hidden: ["s"])
        rig.window.spin(until: { rig.window.firstResponder is NSTableView })
        rig.window.settle()
        rig.window.press(" ")
        rig.window.press(.down)
        rig.window.settle()
        rig.window.press(" ")
        rig.window.press(.down)
        rig.window.settle()
        rig.window.press(" ")
        rig.window.press(.up)
        rig.window.settle()
        rig.window.press(" ")
        rig.window.settle()
        expectEqual(rig.state.shown, ["w false", "h false", "s true", "h false"])
    },
    test("Many calendars scroll, and the arrows bring each into view") {
        let many = (1...30).map { CalendarName(id: "\($0)", title: "Calendar \($0)", color: "#1BADF8") }
        let rig = PaneRig(access: .allowed, calendars: many)
        expect(rig.hosting.fittingSize.height < 320, "\(rig.hosting.fittingSize)")
        rig.window.spin(until: { rig.window.firstResponder is NSTableView })
        let table = try require(rig.window.firstResponder as? NSTableView)
        for _ in 1..<30 { rig.window.press(.down) }
        rig.window.settle()
        expect(table.rows(in: table.visibleRect).contains(29), "the last is in view: \(table.rows(in: table.visibleRect))")
        rig.window.press(" ")
        rig.window.settle()
        expectEqual(rig.state.shown, ["30 false"])
    },
    test("Not asked, or refused, there's one button and no list; Space on it asks") {
        for access in [CalendarAccess.notAsked, .refused] {
            let rig = PaneRig(access: access, calendars: [Week.work])
            expect(rig.hosting.descendants(NSTableView.self).isEmpty, "no list")
            let walk = KeyWalk(rig.window)
            guard walk.keyboardNavigation else { continue }
            walk.press(.tab)
            walk.press(.space)
            expectEqual(rig.state.asked, 1, "\(access)")
        }
    },
    test("It reads which calendars there are as it appears, with no file open, and hears of access given in System Settings") {
        let world = try CalendarWorld(access: .refused)
        let pane = try require(world.registry.settingsPanes.first)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: pane.view())
        window.settle()
        world.settle()
        expectEqual(world.hub.access, .refused)
        world.source.given = .allowed
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        world.settle()
        expectEqual(world.hub.calendars, [Week.work, Week.home])
    },
])
