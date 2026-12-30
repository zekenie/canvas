import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Scheduling
import TestKit
import os

// What the hub's and the board's tests run in: a pretend calendar, a time of day and the editors' timers moved together by hand, and
// boards with the kit on them.

/// The time of day, and the Mac's time zone, moved by hand.
final class TestClock: Sendable {
    private let state: OSAllocatedUnfairLock<(now: Date, zone: Calendar)>
    init(_ now: Date, _ zone: Calendar) { state = OSAllocatedUnfairLock(initialState: (now, zone)) }
    var now: Date {
        get { state.withLock { $0.now } }
        set { state.withLock { $0.now = newValue } }
    }
    var zone: Calendar {
        get { state.withLock { $0.zone } }
        set { state.withLock { $0.zone = newValue } }
    }
}

/// Something to plan on a day.
struct Plan: BoxShapeProps {
    static let kind: ShapeKind = "plan"
    static let properties = Properties<Plan> { Property("frame", \.frame).required() }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}
private struct PlanDefinition {}
extension PlanDefinition: ShapeDefinition {
    func render(_: ShapeRecord<Plan>, in _: RenderContext) {}
}
extension PlanDefinition: SlotSized {
    func unscheduledSize(of shape: ShapeRecord<Plan>, in _: ShapeContext) -> CGSize { shape.props.frame.size }
}

private struct PlanPlugin: CanvasPlugin {
    var id: PluginID { "test-plan" }
    func register(into registrar: inout PluginRegistrar) { registrar.shape(PlanDefinition()) { $0.schedulable() } }
}

@MainActor private final class Pages {
    var pages: [URL] = []
}

@MainActor
final class CalendarWorld {
    let source: PretendCalendar
    let clock: TestClock
    let hub: CalendarHub
    let registry: Registry
    /// What a board refused to change.
    let refusals = RefusalLog()
    /// The pages opened.
    var pages: [URL] { opened.pages }
    private let opened: Pages
    private(set) var boards: [EditorHarness] = []

    init(_ events: [CalendarEvent] = [], calendars: [CalendarName] = [Week.work, Week.home], access: CalendarAccess = .allowed, now: Date? = nil,
         choices: CalendarChoices? = nil, wrapping: (PretendCalendar) -> any CalendarSource = { $0 }) throws {
        source = PretendCalendar(calendars: calendars, events: events, access: access)
        let clock = TestClock(now ?? Week.at(Week.monday, "08:00"), Week.zone)
        self.clock = clock
        let opened = Pages()
        self.opened = opened
        hub = CalendarHub(source: wrapping(source), clock: { clock.now }, zone: { clock.zone }, choices: choices) { opened.pages.append($0) }
        registry = try Registry(plugins: kitPlugins(hub) + [LinksPlugin(), PocketsPlugin(), PlanPlugin(), ParcelPlugin(), FreezingPlugin(log: refusals)])
    }

    /// A file of some days, as File ▸ New makes one: its days, and nothing on them.
    func file(_ first: CivilDay = Week.monday, days: Int = 1, heard: Date? = nil) -> CanvasFile {
        let board = EditorHarness { CanvasEditor(registry: registry, scheduler: $0) }
        board.editor.start(NewFile(name: "Days") { transaction in
            transaction.setFileValue(CalendarSpanProperty.self, to: CalendarSpan(first: first, count: days, heard: heard))
        })
        return board.file
    }

    @discardableResult
    func open(_ file: CanvasFile, seen: Bool = true) -> EditorHarness {
        let registry = registry
        let board = EditorHarness { CanvasEditor(registry: registry, file: file, scheduler: $0) }
        boards.append(board)
        if seen { show(board) }
        return board
    }

    /// Its window comes on screen, or goes.
    func show(_ board: EditorHarness, _ isShown: Bool = true) {
        board.editor.viewportDidResize(to: CGSize(width: 900, height: 700))
        board.editor.setOnScreen(isShown)
        settle()
    }

    func close(_ board: EditorHarness) { boards.removeAll { $0 === board } }

    /// Lets what's being asked, and what waits a moment for more, land.
    func settle(file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<4 {
            pass(0.1)
            spinRunLoop(until: { !hub.isAtWork }, file: file, line: line)
        }
        pass(0)
    }

    /// The calendar changes, and it's read again.
    func change(file: StaticString = #fileID, line: UInt = #line, _ body: (PretendCalendar) -> Void) {
        let before = source.readings
        body(source)
        spinRunLoop(until: {
            pass(0.25)
            return source.readings > before && !hub.isAtWork
        }, file: file, line: line)
        settle()
    }
    func change(_ events: [CalendarEvent], file: StaticString = #fileID, line: UInt = #line) { change(file: file, line: line) { $0.events = events } }

    /// `settle` for a file that might keep asking: a timer fires only once it's due, and so many times at most, so what comes round
    /// without end fails a test rather than hangs it.
    func settleWithin(file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<8 {
            clock.now += 0.25
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
            for board in boards {
                board.scheduler.skip(by: .seconds(0.25))
                for _ in 0..<20 where board.scheduler.dueCount > 0 { board.scheduler.runNext() }
            }
            spinRunLoop(until: { !hub.isAtWork }, file: file, line: line)
        }
        expectEqual(boards.map(\.scheduler.dueCount), boards.map { _ in 0 }, "something comes round without end", file: file, line: line)
    }

    /// The calendar changes under a file that might keep asking.
    func changeWithin(_ events: [CalendarEvent], file: StaticString = #fileID, line: UInt = #line) {
        source.events = events
        settleWithin(file: file, line: line)
    }

    /// Time passes: the time of day and every board's timers.
    func pass(_ seconds: TimeInterval) {
        clock.now += seconds
        for board in boards { board.scheduler.advance(by: .seconds(seconds)) }
    }

    /// It's that time, which the Mac slept through.
    func wake(at moment: Date) {
        clock.now = moment
        hub.timeMoved()
        settle()
    }

    /// The Mac is in another time zone.
    func travel(to zone: String) {
        var there = Calendar(identifier: .gregorian)
        there.timeZone = TimeZone(identifier: zone)!
        clock.zone = there
        hub.timeMoved()
        settle()
    }

    // MARK: What a file has

    func meeting(_ key: String) -> ShapeID { CalendarID.meeting(made: key) }

    /// A day's meetings, as they'd be read off it: `standup 09:30-09:45`, and what became of one that's off the calendar.
    func day(_ day: CivilDay, of board: EditorHarness) -> [String] {
        board.editor.calendar!.meetings(on: day).map { card in
            [card.props.name, card.props.when.flatMap { $0.slot?.text } ?? "all day", card.props.off?.text].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// Puts a box on a board, as somebody would.
    @discardableResult
    func put(on owner: ShapeID?, of board: EditorHarness) -> ShapeID {
        let id = ShapeID()
        board.editor.transact(on: owner.map { BoardID(owner: $0) } ?? .root, "Add") { $0.insert(ShapeRecord(id: id, Box(CGRect(x: 2000, y: 0, width: 50, height: 50)))) }
        return id
    }
}
